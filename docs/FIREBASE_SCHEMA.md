# Set El Kol (ست الكل) — Firebase Realtime Database Schema & Indexing

**Backend:** Firebase Realtime Database (`https://set-elkol-default-rtdb.firebaseio.com`)  
**Engine Rules File:** `database.rules.json`

---

## 1. Root Collections Overview

| Path | Sensitivity | Who Reads | Who Writes |
|---|---|---|---|
| `/admins/$uid` | Critical | Owner (`$uid`) & Admins | Trusted Admin Console / Cloud Function ONLY (`false` for normal clients) |
| `/profiles/$uid` | PII | Owner (`$uid`) & Admins | Owner (strict allowlisted fields only, immutable role escalation) & Admins |
| `/vendors/$vendorId` | Public Storefront | Public (`true`) | Vendor owner (`$vendorId`) for storefront details; Admins for `verified`/`is_active`/`commission_rate` |
| `/vendors_private/$vendorId` | Sensitive PII/Bank | Owner (`$vendorId`) & Admins | Owner (`$vendorId`) & Admins |
| `/categories/$categoryId` | Public Catalog | Public (`true`) | Admins only |
| `/banners/$bannerId` | Public Promo | Public (`true`) | Admins only |
| `/products/$productId` | Public Menu | Public (`true`) | Owning Vendor (immutable `vendor_id`) & Admins |
| `/addresses/$uid/$addressId` | PII | Owner (`$uid`) & Admins | Owner (`$uid`) only |
| `/favorites/$uid/$productId` | User Prefs | Owner (`$uid`) | Owner (`$uid`) only |
| `/orders/$orderId` | Transactional | Customer (`customer_id`), Vendor (`vendor_id` or `vendor_ids/$uid`), Admin | Validated creation by Customer / Cloud Function; constrained status updates |
| `/reviews/$productId/$reviewId` | Public Feedback | Public (`true`) | Verified customer (`customer_id === auth.uid`) |
| `/promo_codes/$promoId` | Commercial | Authenticated Users (`auth != null`) | Admins only |
| `/promo_code_usage/$usageId` | Audit | Customer (`user_id === auth.uid`) & Admins | Created once on order checkout (`newData` only, no overwrite) |
| `/payment_transactions/$txId` | Financial | Order Customer & Admins | Created as `pending` by Customer / CF; status updated by Admin / CF ONLY |
| `/support_tickets/$ticketId` | Support PII | Ticket owner & Admins | Ticket owner (create) & Admins (status/resolve) |
| `/support_messages/$ticketId/$msgId` | Support Chat | Ticket owner & Admins | Ticket owner & Admins |
| `/notifications/$uid/$notifId` | User Inbox | Owner (`$uid`) & Admins | Admins / Cloud Functions (create), Owner (update `is_read` / delete) |
| `/app_settings` | Platform Config | Public / App Clients | Admins only |

---

## 2. Detailed Node Contracts

### `/admins/$uid`
- Value: `true` (boolean)
- Only exists for verified platform administrators. Not client-writable via RTDB.

### `/profiles/$uid`
```json
{
  "id": "string (=== $uid)",
  "full_name": "string (1..100 chars)",
  "phone": "string (optional, validated format)",
  "email": "string (optional)",
  "avatar_url": "string (optional, <= 500KB)",
  "role": "customer | vendor (NEVER 'admin' via client write)",
  "governorate": "string",
  "area": "string",
  "is_suspended": "boolean (admin-write only)",
  "created_at": "ISO-8601 string",
  "updated_at": "ISO-8601 string"
}
```

### `/vendors/$vendorId` (Public Storefront — NO Personal Phone/Email/National ID)
```json
{
  "id": "string (=== $vendorId)",
  "owner_id": "string (=== $vendorId)",
  "shop_name": "string (2..80 chars)",
  "description": "string",
  "logo_url": "string (optional)",
  "cover_url": "string (optional)",
  "governorate": "string",
  "area": "string",
  "latitude": "number (optional)",
  "longitude": "number (optional)",
  "delivery_radius_km": "number (default 10)",
  "business_hours": {
    "open": "09:00",
    "close": "23:00"
  },
  "is_verified": "boolean (Admin controlled)",
  "is_active": "boolean (Admin controlled — suspend disables)",
  "is_open": "boolean (Vendor toggle)",
  "delivery_available": "boolean",
  "pickup_available": "boolean",
  "delivery_fee": "number (>= 0)",
  "min_order_amount": "number (>= 0)",
  "rating": "number (0..5)",
  "total_reviews": "number (>= 0)",
  "created_at": "ISO-8601 string"
}
```

### `/products/$productId`
```json
{
  "id": "string",
  "vendor_id": "string (IMMUTABLE after creation)",
  "category_id": "string",
  "name": "string (2..120 chars)",
  "name_en": "string (optional)",
  "description": "string",
  "ingredients": "string (optional)",
  "allergens": "string (optional)",
  "price": "number (> 0)",
  "discount_price": "number (optional, > 0 && < price)",
  "image_url": "string (URL or compressed base64 <= 500KB)",
  "prep_time_minutes": "number (1..240)",
  "serving_size": "string",
  "stock_quantity": "number (optional, >= 0)",
  "is_available": "boolean",
  "is_deleted": "boolean (soft-delete; once deleted cannot be un-deleted unless Admin)",
  "is_featured": "boolean (Admin controlled or default false)",
  "is_spicy": "boolean",
  "is_healthy": "boolean",
  "rating": "number",
  "total_reviews": "number",
  "created_at": "ISO-8601 string",
  "updated_at": "ISO-8601 string"
}
```

### `/orders/$orderId`
```json
{
  "id": "string",
  "order_number": "string",
  "customer_id": "string (IMMUTABLE, === auth.uid on create)",
  "customer_name": "string",
  "customer_phone": "string",
  "vendor_id": "string (Primary vendor ID)",
  "vendor_ids": {
    "<vendorId>": true
  },
  "items": [
    {
      "product_id": "string",
      "product_name": "string (historical snapshot — IMMUTABLE)",
      "vendor_id": "string",
      "unit_price": "number (> 0, historical snapshot — IMMUTABLE)",
      "quantity": "number (>= 1)",
      "total_price": "number (> 0, historical snapshot — IMMUTABLE)"
    }
  ],
  "subtotal": "number (> 0)",
  "delivery_fee": "number (>= 0)",
  "discount_amount": "number (>= 0)",
  "total_amount": "number (> 0)",
  "promo_code": "string (optional)",
  "delivery_type": "delivery | pickup",
  "delivery_address": {
    "label": "string",
    "governorate": "string",
    "area": "string",
    "street": "string",
    "latitude": "number (optional)",
    "longitude": "number (optional)"
  },
  "payment_method": "cash_on_delivery | instapay | vodafone_cash | online_card",
  "payment_reference": "string (optional)",
  "payment_status": "pending | awaiting_verification | verified | failed | refunded",
  "status": "pending | accepted | preparing | ready | out_for_delivery | completed | cancelled | rejected",
  "status_history": [
    {
      "status": "string",
      "timestamp": "ISO-8601 string",
      "actor_id": "string",
      "note": "string"
    }
  ],
  "driver_location": {
    "latitude": "number",
    "longitude": "number",
    "updated_at": "ISO-8601 string"
  },
  "cancel_reason": "string (optional)",
  "estimated_delivery_time": "string (optional)",
  "created_at": "ISO-8601 string",
  "updated_at": "ISO-8601 string"
}
```

---

## 3. Order & Payment State Machines

### Order Lifecycle (`status`)
```
  pending ──> accepted ──> preparing ──> ready ──> out_for_delivery ──> completed
     |           |             |           |
     +--> rejected             |           +--> completed (for pickup orders)
     +--> cancelled <----------+-----------+
```
- **Customer** may only transition `pending` -> `cancelled`.
- **Vendor** (`vendor_id` or `vendor_ids/$uid`) may transition:
  - `pending` -> `accepted` | `rejected`
  - `accepted` -> `preparing` | `cancelled`
  - `preparing` -> `ready` | `cancelled`
  - `ready` -> `out_for_delivery` | `completed`
  - `out_for_delivery` -> `completed`
- **Admin** may cancel/refund or intervene on disputes with audit log entry in `status_history`.

### Payment Lifecycle (`payment_status`)
```
  pending ──> awaiting_verification (customer submits InstaPay/Vodafone ref) ──> verified (Admin/Webhook)
     |                                                                             |
     +--------------------------------------------------------------------------> failed / refunded
```
Clients can **NEVER** write `verified`, `paid`, or `refunded`.

---

## 4. Required RTDB Indexes (`.indexOn`)

- `products`: `["vendor_id", "category_id", "is_deleted", "is_available", "is_featured"]`
- `orders`: `["customer_id", "vendor_id", "status", "payment_status", "created_at"]`
- `vendors`: `["governorate", "is_verified", "is_active"]`
- `promo_codes`: `["code", "is_active"]`
- `support_tickets`: `["user_id", "status"]`
- `reviews/$productId`: `["customer_id", "rating", "created_at"]`
