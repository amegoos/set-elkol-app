import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/constants/route_names.dart';
import '../../../../core/constants/storage_keys.dart';
import '../../../../core/domain/entities/user_profile.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../../../core/utils/validators.dart';

// ── Auth State ───────────────────────────────────────────────────────────────

enum AuthStatus {
  initial,
  loading,
  resolvingRole,
  authenticated,
  accessDenied,
  unauthenticated,
  error,
}

class AuthState {
  const AuthState({
    this.status = AuthStatus.initial,
    this.user,
    this.profile,
    this.errorMessage,
    this.phoneVerificationId,
  });

  final AuthStatus status;
  final fb_auth.User? user;
  final UserProfile? profile;
  final String? errorMessage;
  final String? phoneVerificationId;

  bool get isAuthenticated => status == AuthStatus.authenticated;
  bool get isLoading =>
      status == AuthStatus.loading || status == AuthStatus.resolvingRole;
  bool get isResolvingRole => status == AuthStatus.resolvingRole;
  bool get isAccessDenied => status == AuthStatus.accessDenied;

  AuthState copyWith({
    AuthStatus? status,
    fb_auth.User? user,
    UserProfile? profile,
    String? errorMessage,
    String? phoneVerificationId,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      profile: profile ?? this.profile,
      errorMessage: errorMessage ?? this.errorMessage,
      phoneVerificationId: phoneVerificationId ?? this.phoneVerificationId,
    );
  }
}

// ── Auth Notifier ────────────────────────────────────────────────────────────

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier(this._ref) : super(const AuthState()) {
    _initialize();
  }

  static const String officialAdminEmail = 'setelkol.support@gmail.com';

  final Ref _ref;
  StreamSubscription<fb_auth.User?>? _authSub;
  StreamSubscription<DatabaseEvent>? _profileSub;
  String? _phoneVerificationId;
  int _loadEpoch = 0;

  fb_auth.FirebaseAuth get _auth => _ref.read(firebaseAuthProvider);
  FirebaseDatabase get _db => _ref.read(firebaseDatabaseProvider);

  void _clearLoggedOutFlag() {
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      prefs.setBool(StorageKeys.explicitlyLoggedOut, false);
    } catch (_) {}
  }

  void _initialize() {
    debugPrint('[Auth] Initializing Firebase AuthNotifier...');
    if (Firebase.apps.isEmpty) {
      state = const AuthState(status: AuthStatus.unauthenticated);
      return;
    }

    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      final wasLoggedOut =
          prefs.getBool(StorageKeys.explicitlyLoggedOut) ?? false;
      if (wasLoggedOut) {
        debugPrint(
            '[Auth] User previously logged out. Suppressing auto-login.');
        _auth.signOut().catchError((_) {});
        state = const AuthState(status: AuthStatus.unauthenticated);
        return;
      }
    } catch (_) {}

    if (kIsWeb) {
      _auth.getRedirectResult().then((userCredential) async {
        final user = userCredential.user;
        if (user != null) {
          debugPrint('[Auth] getRedirectResult success: uid=${user.uid}');
          await _loadProfile(user);
        }
      }).catchError((err) {
        debugPrint('[Auth] getRedirectResult ignored: $err');
      });
    }

    _authSub = _auth.authStateChanges().listen((fb_auth.User? user) {
      debugPrint('[Auth] Auth state changed: userId=${user?.uid}');
      try {
        final prefs = _ref.read(sharedPreferencesProvider);
        if (prefs.getBool(StorageKeys.explicitlyLoggedOut) == true) {
          state = const AuthState(status: AuthStatus.unauthenticated);
          return;
        }
      } catch (_) {}

      if (user != null) {
        _loadProfile(user);
      } else {
        _profileSub?.cancel();
        state = const AuthState(status: AuthStatus.unauthenticated);
      }
    });

    final currentUser = _auth.currentUser;
    if (currentUser != null) {
      try {
        final prefs = _ref.read(sharedPreferencesProvider);
        if (prefs.getBool(StorageKeys.explicitlyLoggedOut) == true) {
          state = const AuthState(status: AuthStatus.unauthenticated);
          return;
        }
      } catch (_) {}
      _loadProfile(currentUser);
    } else {
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  /// Verifies server-assigned admin authorization strictly via Firebase Custom Claims,
  /// `/admins/$uid`, or trusted `verifyAdminSession` Cloud Function — NEVER by email alone.
  Future<bool> _resolveIsAdmin(fb_auth.User user) async {
    try {
      final tokenResult = await user.getIdTokenResult();
      if (tokenResult.claims?['admin'] == true) {
        return true;
      }
    } catch (_) {}

    // Force-refresh ID token once in case Custom Claims were recently updated
    try {
      final refreshed = await user
          .getIdTokenResult(true)
          .timeout(const Duration(seconds: 4));
      if (refreshed.claims?['admin'] == true) {
        return true;
      }
    } catch (_) {}

    try {
      final adminSnap = await _db
          .ref('admins/${user.uid}')
          .get()
          .timeout(const Duration(seconds: 6));
      if (adminSnap.exists && adminSnap.value == true) {
        return true;
      }
    } catch (_) {}

    try {
      final fn = _ref.read(firebaseFunctionsProvider);
      final res = await fn
          .httpsCallable('verifyAdminSession')
          .call()
          .timeout(const Duration(seconds: 6));
      final data = res.data;
      if (data is Map && data['isAdmin'] == true) {
        try {
          await user.getIdTokenResult(true);
        } catch (_) {}
        return true;
      }
    } catch (_) {}

    return false;
  }

  Future<void> retryRoleResolution() async {
    final user = state.user ?? _auth.currentUser;
    if (user == null) {
      state = const AuthState(status: AuthStatus.unauthenticated);
      return;
    }
    await _loadProfile(user);
  }

  Future<void> _loadProfile(fb_auth.User user) async {
    final epoch = ++_loadEpoch;
    debugPrint('[Auth] Profile lookup started: uid=${user.uid}');
    _clearLoggedOutFlag();

    // Enter explicit role-resolution state before deciding route so UI cannot flash Customer/Vendor
    state = AuthState(
      status: AuthStatus.resolvingRole,
      user: user,
      profile: null,
      errorMessage: null,
    );

    final isOfficialAdminAccount =
        (user.email ?? '').trim().toLowerCase() == officialAdminEmail;

    try {
      final isAdmin = await _resolveIsAdmin(user);
      if (_loadEpoch != epoch) return;

      // Fail-closed: official admin email without valid server Admin authorization
      // is shown Access Denied rather than routing into Customer Home or Vendor Dashboard.
      if (isOfficialAdminAccount && !isAdmin) {
        debugPrint(
            '[Auth] Official admin email authenticated without verified server admin claim.');
        state = AuthState(
          status: AuthStatus.accessDenied,
          user: user,
          profile: null,
          errorMessage:
              'الحساب الرسمي ($officialAdminEmail) يتطلب تفعيل صلاحية الإدارة على الخادم (Custom Claims / Admins Allowlist) ولا يمكن فتح لوحة الإدارة أو العميل بدونه.',
        );
        return;
      }

      final profileRef = _db.ref('profiles/${user.uid}');
      final snapshot =
          await profileRef.get().timeout(const Duration(seconds: 6));
      if (_loadEpoch != epoch) return;

      if (!snapshot.exists || snapshot.value == null) {
        final role = isAdmin ? UserRole.admin : UserRole.customer;
        final nowIso = DateTime.now().toIso8601String();

        final initialData = {
          'id': user.uid,
          'email': user.email,
          'phone': user.phoneNumber,
          'full_name': user.displayName ??
              (isAdmin
                  ? 'إدارة ست الكل'
                  : (user.phoneNumber ?? 'مستخدم ست الكل')),
          'role': isAdmin ? 'admin' : 'customer',
          'avatar_url': user.photoURL,
          'created_at': nowIso,
          'updated_at': nowIso,
        };

        await profileRef.set(initialData);
        if (_loadEpoch != epoch) return;

        final profile = UserProfile(
          id: user.uid,
          name: initialData['full_name'] as String,
          phone: user.phoneNumber,
          email: user.email,
          profileImage: user.photoURL,
          role: role,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        state = AuthState(
          status: AuthStatus.authenticated,
          user: user,
          profile: profile,
        );
        return;
      }

      // Existing profile found — preserve vendor/customer role, override strictly if verified Admin
      final data = Map<String, dynamic>.from(snapshot.value as Map);
      final isSuspended = data['is_suspended'] == true;
      if (isSuspended) {
        await _auth.signOut();
        if (_loadEpoch != epoch) return;
        state = const AuthState(
          status: AuthStatus.unauthenticated,
          errorMessage: 'تم إيقاف هذا الحساب. يرجى التواصل مع الدعم الفني.',
        );
        return;
      }

      final roleStr = (data['role'] as String? ?? 'customer').toLowerCase();
      UserRole role;
      if (isAdmin) {
        role = UserRole.admin;
      } else if (roleStr == 'vendor') {
        role = UserRole.vendor;
      } else {
        role = UserRole.customer;
      }

      final profile = UserProfile(
        id: user.uid,
        name: data['full_name'] as String? ??
            user.displayName ??
            (isAdmin ? 'إدارة ست الكل' : 'عميل ست الكل'),
        phone: data['phone'] as String? ?? user.phoneNumber,
        email: data['email'] as String? ?? user.email,
        profileImage: data['avatar_url'] as String? ?? user.photoURL,
        governorate: data['governorate'] as String?,
        area: data['area'] as String?,
        isSuspended: isSuspended,
        role: role,
        createdAt: DateTime.tryParse(data['created_at'] as String? ?? '') ??
            DateTime.now(),
        updatedAt: DateTime.tryParse(data['updated_at'] as String? ?? '') ??
            DateTime.now(),
      );

      debugPrint(
          '[Auth] Profile loaded: name=${profile.name}, role=${profile.role.name}');

      state = AuthState(
        status: AuthStatus.authenticated,
        user: user,
        profile: profile,
      );
    } catch (e) {
      if (_loadEpoch != epoch) return;
      debugPrint('[Auth] Error loading profile from RTDB: $e');

      // Re-check cached Custom Claim if RTDB failed so verified admins still reach /adminDashboard
      var hasVerifiedClaim = false;
      try {
        final token = await user.getIdTokenResult();
        hasVerifiedClaim = token.claims?['admin'] == true;
      } catch (_) {}

      if (hasVerifiedClaim) {
        state = AuthState(
          status: AuthStatus.authenticated,
          user: user,
          profile: UserProfile(
            id: user.uid,
            name: user.displayName ?? 'إدارة ست الكل',
            phone: user.phoneNumber,
            email: user.email,
            profileImage: user.photoURL,
            role: UserRole.admin,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        return;
      }

      if (isOfficialAdminAccount) {
        state = AuthState(
          status: AuthStatus.accessDenied,
          user: user,
          errorMessage:
              'تعذر التحقق من صلاحية الإدارة من الخادم. يرجى التأكد من الاتصال وتفعيل صلاحية Admin.',
        );
        return;
      }

      // Safe least-privilege customer fallback only for non-admin accounts on transient network error
      final profile = UserProfile(
        id: user.uid,
        name: user.displayName ?? 'مستخدم ست الكل',
        phone: user.phoneNumber,
        email: user.email,
        profileImage: user.photoURL,
        role: UserRole.customer,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      state = AuthState(
        status: AuthStatus.authenticated,
        user: user,
        profile: profile,
      );
    }
  }

  // ── Error Mapping ───────────────────────────────────────────────────────────

  String _friendlyAuthError(dynamic e) {
    if (e is fb_auth.FirebaseAuthException) {
      final msgLower = (e.message ?? '').toLowerCase();
      if (msgLower.contains('region enabled') ||
          msgLower.contains('sms region') ||
          e.code.contains('region-blocked') ||
          e.code == 'captcha-check-failed') {
        return 'إرسال الرسائل لمصر مقيد في فايربيز حالياً. يرجى الدخول بالبريد الإلكتروني، أو حساب Google، أو الضغط على الدخول التجريبي السريع.';
      }
      if (msgLower.contains('missing initial state') ||
          msgLower.contains('sessionstorage') ||
          msgLower.contains('storage-partitioned') ||
          msgLower.contains('unauthorized-domain') ||
          e.code == 'unauthorized-domain' ||
          e.code == 'missing-initial-state') {
        return 'تسجيل الدخول بحساب Google مقيد في المتصفح المحلي. يرجى تجربة التطبيق على الهاتف/المحاكي أو الدخول بالبريد.';
      }
      switch (e.code) {
        case 'unauthorized-domain':
          return 'نطاق المتصفح غير مفعل في إعدادات Google بـ Firebase Console (Authorized Domains).';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'البريد الإلكتروني أو كلمة المرور غير صحيحة';
        case 'email-already-in-use':
          return 'هذا البريد الإلكتروني مسجل بالفعل. يرجى تسجيل الدخول';
        case 'weak-password':
          return 'كلمة المرور يجب أن تكون 6 أحرف على الأقل';
        case 'invalid-email':
          return 'صيغة البريد الإلكتروني غير صحيحة';
        case 'too-many-requests':
          return 'تم تجاوز الحد المسموح. يرجى الانتظار دقيقة والمحاولة لاحقاً';
        case 'network-request-failed':
          return 'تعذر الاتصال بالخادم. تحقق من اتصال الإنترنت';
        case 'user-disabled':
          return 'تم تعطيل هذا الحساب. يرجى التواصل مع الدعم الفني';
        case 'invalid-verification-code':
          return 'رمز التحقق غير صحيح. تأكد من إدخال الأرقام بشكل سليم';
        case 'session-expired':
          return 'انتهت صلاحية رمز التحقق. يرجى طلب رمز جديد';
        case 'invalid-phone-number':
          return 'رقم الهاتف غير صحيح';
        default:
          if (msgLower.contains('sms') || msgLower.contains('phone')) {
            return 'تعذر إرسال SMS حالياً. يمكنك استخدام الدخول بالبريد أو حساب Google أو الحساب التجريبي';
          }
          return 'خطأ في المصادقة: ${e.message ?? ""}';
      }
    }
    final str = e.toString().toLowerCase();
    if (str.contains('network') || str.contains('socketexception')) {
      return 'تعذر الاتصال بالإنترنت. يرجى التأكد من الاتصال والمحاولة مرة أخرى';
    }
    return 'حدث خطأ أثناء معالجة الطلب. يرجى المحاولة مرة أخرى';
  }

  // ── Sign In with Email ──────────────────────────────────────────────────────

  Future<String?> signInWithEmail(String email, String password) async {
    debugPrint('[Auth] Sign-in started: email=$email');
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);

    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      if (credential.user != null) {
        await _loadProfile(credential.user!);
        return null;
      }
      const msg = 'فشل تسجيل الدخول: لم يتم استلام بيانات المستخدم';
      state = const AuthState(
          status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } on fb_auth.FirebaseAuthException catch (e) {
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } catch (e) {
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    }
  }

  // ── Sign Up with Email ──────────────────────────────────────────────────────

  Future<String?> signUpWithEmail({
    required String email,
    required String password,
    required String name,
    String? phone,
  }) async {
    debugPrint('[Auth] Sign-up started: email=$email, name=$name');
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);

    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      final user = credential.user;
      if (user != null) {
        await user.updateDisplayName(name.trim());

        final nowIso = DateTime.now().toIso8601String();

        await _db.ref('profiles/${user.uid}').set({
          'id': user.uid,
          'email': email.trim(),
          'phone': phone?.trim(),
          'full_name': name.trim(),
          'role': 'customer',
          'created_at': nowIso,
          'updated_at': nowIso,
        });

        await _loadProfile(user);
        return null;
      }

      const msg = 'تعذر إنشاء الحساب. يرجى المحاولة مرة أخرى';
      state = const AuthState(
          status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } on fb_auth.FirebaseAuthException catch (e) {
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } catch (e) {
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    }
  }

  // ── Google Sign In ──────────────────────────────────────────────────────────

  Future<String?> signInWithGoogle() async {
    debugPrint('[Auth] Google Sign-In started (kIsWeb=$kIsWeb)...');
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);

    try {
      if (kIsWeb) {
        final googleProvider = fb_auth.GoogleAuthProvider();
        googleProvider.addScope('email');
        googleProvider.addScope('profile');
        googleProvider.setCustomParameters({'prompt': 'select_account'});

        try {
          final userCredential = await _auth.signInWithPopup(googleProvider);
          final user = userCredential.user;

          if (user != null) {
            await _loadProfile(user);
            return null;
          }
        } catch (popupError) {
          debugPrint(
              '[Auth] signInWithPopup error: $popupError, attempting redirect...');
          try {
            await _auth.signInWithRedirect(googleProvider);
            return null;
          } catch (redirectError) {
            debugPrint('[Auth] signInWithRedirect error: $redirectError');
            state = state.copyWith(status: AuthStatus.unauthenticated);
            return 'تسجيل الدخول بحساب Google مقيد في المتصفح المحلي. يرجى تجربة التطبيق على الهاتف/المحاكي أو الدخول بالبريد.';
          }
        }
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        // On iOS, use Firebase Auth's OAuth Provider with the authorized HTTPS domain:
        // https://set-elkol.firebaseapp.com/__/auth/handler.
        // This avoids the 'Custom scheme URIs are not allowed for WEB client type' error!
        try {
          final googleProvider = fb_auth.GoogleAuthProvider();
          googleProvider.addScope('email');
          googleProvider.addScope('profile');
          final userCredential = await _auth.signInWithProvider(googleProvider);
          final user = userCredential.user;

          if (user != null) {
            await _loadProfile(user);
            return null;
          }
          const msg = 'تعذر إكمال تسجيل الدخول عبر Google';
          state = const AuthState(
              status: AuthStatus.unauthenticated, errorMessage: msg);
          return msg;
        } on fb_auth.FirebaseAuthException catch (e) {
          if (e.code == 'popup-closed-by-user' ||
              e.code == 'canceled' ||
              e.code == 'web-context-cancelled') {
            state = state.copyWith(status: AuthStatus.unauthenticated);
            return null;
          }
          debugPrint('[Auth] iOS Google OAuth error: ${e.code} / ${e.message}');
          final msg = _friendlyAuthError(e);
          state =
              AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
          return msg;
        } catch (e) {
          debugPrint('[Auth] iOS Google OAuth general error: $e');
          final msg = _friendlyAuthError(e);
          state =
              AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
          return msg;
        }
      } else {
        final GoogleSignIn googleSignIn = GoogleSignIn(
          serverClientId:
              '387458633968-b2ajsdgq78829nckr9pgj1p8anp2dnta.apps.googleusercontent.com',
          scopes: ['email', 'profile'],
        );

        // Always clear prior Google cache so the native account picker dialog appears
        try {
          await googleSignIn.signOut();
        } catch (_) {}

        final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
        if (googleUser == null) {
          state = state.copyWith(status: AuthStatus.unauthenticated);
          return null;
        }

        final GoogleSignInAuthentication googleAuth =
            await googleUser.authentication;

        final fb_auth.OAuthCredential credential =
            fb_auth.GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );

        final userCredential = await _auth.signInWithCredential(credential);
        final user = userCredential.user;

        if (user != null) {
          await _loadProfile(user);
          return null;
        }
      }

      const msg = 'فشل تسجيل الدخول عبر حساب Google';
      state = const AuthState(
          status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } on fb_auth.FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' || e.code == 'canceled') {
        state = state.copyWith(status: AuthStatus.unauthenticated);
        return null;
      }
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } catch (e) {
      debugPrint('[Auth] Google Sign-In error: $e');
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    }
  }

  // ── Sign in with Apple (iOS) ────────────────────────────────────────────────

  Future<String?> signInWithApple() async {
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);

    try {
      final appleProvider = fb_auth.AppleAuthProvider();
      appleProvider.addScope('email');
      appleProvider.addScope('name');

      final userCredential = await _auth.signInWithProvider(appleProvider);
      final user = userCredential.user;

      if (user != null) {
        await _loadProfile(user);
        return null;
      }

      const msg = 'فشل تسجيل الدخول عبر Apple';
      state = const AuthState(
          status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } on fb_auth.FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' ||
          e.code == 'canceled' ||
          e.code == 'web-context-cancelled') {
        state = state.copyWith(status: AuthStatus.unauthenticated);
        return null;
      }
      debugPrint('[Auth] Apple Sign-In Firebase error: ${e.code} / ${e.message}');
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } catch (e) {
      debugPrint('[Auth] Apple Sign-In error: $e');
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    }
  }

  // ── Phone OTP (SMS) ────────────────────────────────────────────────────────

  Future<String?> signInWithPhoneOtp({required String phone}) async {
    debugPrint('[Auth] Firebase phone verification requested for: $phone');
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);

    final formattedPhone = Validators.formatEgyptianPhoneForSupabase(phone);
    final completer = Completer<String?>();

    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: formattedPhone,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (fb_auth.PhoneAuthCredential credential) async {
          debugPrint('[Auth] Phone auto-verification completed');
          try {
            final userCredential = await _auth.signInWithCredential(credential);
            if (userCredential.user != null) {
              await _loadProfile(userCredential.user!);
            }
          } catch (_) {}
        },
        verificationFailed: (fb_auth.FirebaseAuthException e) {
          debugPrint(
              '[Auth] Phone verification failed: ${e.code} - ${e.message}');
          final msg = _friendlyAuthError(e);
          state =
              AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
          if (!completer.isCompleted) completer.complete(msg);
        },
        codeSent: (String verificationId, int? resendToken) {
          debugPrint(
              '[Auth] SMS OTP code sent: verificationId=$verificationId');
          _phoneVerificationId = verificationId;
          state = state.copyWith(
            status: AuthStatus.unauthenticated,
            phoneVerificationId: verificationId,
          );
          if (!completer.isCompleted) completer.complete(null);
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          _phoneVerificationId = verificationId;
        },
      );

      return await completer.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => null,
      );
    } catch (e) {
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    }
  }

  Future<String?> verifyPhoneOtp({
    required String phone,
    required String token,
  }) async {
    debugPrint('[Auth] verifyPhoneOtp started');
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);

    final verificationId = _phoneVerificationId ?? state.phoneVerificationId;
    if (verificationId == null || verificationId.isEmpty) {
      const msg = 'لم يتم العثور على طلب تحقق صالح. أعد إرسال الرمز';
      state = const AuthState(
          status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    }

    try {
      final credential = fb_auth.PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: token.trim(),
      );

      final userCredential = await _auth.signInWithCredential(credential);
      final user = userCredential.user;

      if (user != null) {
        await _loadProfile(user);
        return null;
      }

      const msg = 'رمز التحقق غير صحيح أو منتهي الصلاحية';
      state = const AuthState(
          status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } on fb_auth.FirebaseAuthException catch (e) {
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    } catch (e) {
      final msg = _friendlyAuthError(e);
      state = AuthState(status: AuthStatus.unauthenticated, errorMessage: msg);
      return msg;
    }
  }

  // ── Role Selection ─────────────────────────────────────────────────────────

  Future<String?> setRole(UserRole role) async {
    final user = state.user ?? _auth.currentUser;
    if (user == null) return 'لا يوجد مستخدم مسجل';
    if (role == UserRole.admin ||
        (user.email ?? '').trim().toLowerCase() == officialAdminEmail ||
        state.profile?.isAdmin == true) {
      return 'لا يمكن تعيين أو تغيير صلاحية الإدارة من التطبيق';
    }

    try {
      final profileRef = _db.ref('profiles/${user.uid}');
      await profileRef.update({
        'role': role.name,
        'updated_at': DateTime.now().toIso8601String(),
      });

      if (role == UserRole.vendor) {
        final vendorSnap = await _db.ref('vendors/${user.uid}').get();
        if (!vendorSnap.exists) {
          final nowIso = DateTime.now().toIso8601String();
          final rawName = (user.displayName ?? '').trim();
          final shopName = rawName.length >= 2 ? rawName : 'مطبخ ست الكل';
          await _db.ref('vendors/${user.uid}').set({
            'id': user.uid,
            'owner_id': user.uid,
            'shop_name': shopName,
            'business_name': shopName,
            'is_active': true,
            'is_verified': false,
            'created_at': nowIso,
            'updated_at': nowIso,
          });
        }
      }

      await _loadProfile(user);
      return null;
    } catch (e) {
      return 'خطأ في حفظ الدور: $e';
    }
  }

  // ── Switch Role (Customer ↔ Vendor) ────────────────────────────────────────

  Future<String?> switchRole() async {
    final user = state.user ?? _auth.currentUser;
    final currentProfile = state.profile;
    if (user == null || currentProfile == null) {
      return 'لا يوجد حساب مسجل';
    }
    if (currentProfile.isAdmin ||
        (user.email ?? '').trim().toLowerCase() == officialAdminEmail) {
      return 'لا يمكن تبديل نوع حساب الإدارة';
    }

    final newRole =
        currentProfile.isVendor ? UserRole.customer : UserRole.vendor;

    try {
      await _db.ref('profiles/${user.uid}').update({
        'role': newRole.name,
        'updated_at': DateTime.now().toIso8601String(),
      });

      if (newRole == UserRole.vendor) {
        final vendorSnap = await _db.ref('vendors/${user.uid}').get();
        if (!vendorSnap.exists) {
          final nowIso = DateTime.now().toIso8601String();
          final rawName = currentProfile.name.trim();
          final shopName = rawName.length >= 2 ? rawName : 'مطبخ ست الكل';
          await _db.ref('vendors/${user.uid}').set({
            'id': user.uid,
            'owner_id': user.uid,
            'shop_name': shopName,
            'business_name': shopName,
            'is_active': true,
            'is_verified': false,
            'created_at': nowIso,
            'updated_at': nowIso,
          });
        }
      }

      state = state.copyWith(
        profile: currentProfile.copyWith(role: newRole),
      );
      return null;
    } catch (e) {
      debugPrint('[Auth] Error syncing switched role to RTDB: $e');
      return 'تعذر تبديل نوع الحساب حالياً';
    }
  }

  /// Updates mutable user profile fields only (never role or admin flags).
  Future<String?> updateProfile({
    required String fullName,
    String? phone,
    String? governorate,
    String? area,
  }) async {
    final user = state.user ?? _auth.currentUser;
    final current = state.profile;
    if (user == null || current == null) {
      return 'يجب تسجيل الدخول لتعديل الحساب';
    }
    try {
      final nowIso = DateTime.now().toIso8601String();
      await user.updateDisplayName(fullName.trim());
      await _db.ref('profiles/${user.uid}').update({
        'full_name': fullName.trim(),
        'phone': phone?.trim(),
        'governorate': governorate?.trim(),
        'area': area?.trim(),
        'updated_at': nowIso,
      });
      state = state.copyWith(
        profile: current.copyWith(
          name: fullName.trim(),
          phone: phone?.trim(),
          governorate: governorate?.trim(),
          area: area?.trim(),
          updatedAt: DateTime.now(),
        ),
      );
      return null;
    } catch (e) {
      return 'تعذر تحديث الملف الشخصي: $e';
    }
  }

  // ── Password Reset ─────────────────────────────────────────────────────────

  Future<String?> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
      return null;
    } on fb_auth.FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (e) {
      return _friendlyAuthError(e);
    }
  }

  // ── Debug-Only Demo Mode (explicit opt-in, never available in release or admin)

  void signInAsDemo(UserRole role) {
    if (!kDebugMode || !AppConfig.enableDemoAuth || role == UserRole.admin) {
      debugPrint('[Auth] signInAsDemo blocked in hardened mode');
      return;
    }

    final demoId = role == UserRole.vendor
        ? 'demo-vendor-omahmed-002'
        : 'demo-customer-sara-003';
    final demoName =
        role == UserRole.vendor ? 'أم أحمد (ست الكل)' : 'سارة محمود';
    final demoEmail =
        role == UserRole.vendor ? 'omahmed@setelkol.app' : 'sara@setelkol.app';
    final demoPhone =
        role == UserRole.vendor ? '+201000000001' : '+201000000002';

    final demoProfile = UserProfile(
      id: demoId,
      name: demoName,
      email: demoEmail,
      phone: demoPhone,
      role: role,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    _clearLoggedOutFlag();
    state = AuthState(
      status: AuthStatus.authenticated,
      user: state.user,
      profile: demoProfile,
    );
  }

  // ── Delete Account (Apple Store Review Guideline 5.1.1) ──────────────────────

  Future<String?> deleteAccount() async {
    debugPrint('[Auth] deleteAccount requested');
    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      await signOut();
      return null;
    }

    try {
      // Delete Firebase Auth account first so requires-recent-login fails before data loss
      await currentUser.delete();

      final userId = currentUser.uid;
      try {
        await Future.wait([
          _db.ref('profiles/$userId').remove(),
          _db.ref('addresses/$userId').remove(),
          _db.ref('favorites/$userId').remove(),
          _db.ref('notifications/$userId').remove(),
        ]);
      } catch (e) {
        debugPrint('[Auth] Error cleaning up user database nodes: $e');
      }

      await signOut();
      return null;
    } on fb_auth.FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        return 'لأسباب أمنية، يرجى إعادة تسجيل الدخول ثم إعادة محاولة حذف الحساب';
      }
      return _friendlyAuthError(e);
    } catch (e) {
      return 'تعذر حذف الحساب: $e';
    }
  }

  // ── Sign Out ────────────────────────────────────────────────────────────────

  Future<void> signOut() async {
    debugPrint('[Auth] signOut - clearing Firebase session and local state');
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      await prefs.setBool(StorageKeys.explicitlyLoggedOut, true);
    } catch (_) {}

    try {
      await _auth.signOut();
      try {
        final google = GoogleSignIn();
        await google.signOut();
        await google.disconnect();
      } catch (_) {}
    } catch (e) {
      debugPrint('[Auth] signOut error: $e');
    }
    _profileSub?.cancel();
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _profileSub?.cancel();
    super.dispose();
  }
}

// ── Providers ─────────────────────────────────────────────────────────────────

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(ref);
});

final currentProfileProvider = Provider<UserProfile?>((ref) {
  return ref.watch(authProvider).profile;
});

final currentUserRoleProvider = Provider<UserRole?>((ref) {
  return ref.watch(currentProfileProvider)?.role;
});
