# EDIDS mobile apps

Two Flutter apps (Android) and one shared Dart package.

| Folder | What it is | Who uses it |
|---|---|---|
| `customer_app/` | Customer App: login, address, browse eggs, order, pay, track | Customers |
| `business_app/` | Business App: one app, login decides the screens | Farm owner, farm staff, retailers |
| `packages/edids_core/` | API client, models, Hindi/English text, shared widgets | Both apps |

There are no web dashboards: owner and retailers work from the phone (SRS v1.1).
Hindi is the default language; English is one tap away.

## What each app does

**Customer App**: mobile OTP login, delivery address with GPS, live stock from
the nearest eligible shop, cart and checkout (minimum order, delivery charge,
free-delivery limit), cash on delivery or Razorpay online payment, order
tracking with delivery code, cancel, notifications, profile.

**Business App**
- Owner / farm staff: dashboard, egg varieties and prices, batches and farm
  stock (block, unblock, write-off, count correction), stock at every shop,
  stock history, sending stock to shops (drafts, cancel, settling damaged or
  short eggs), all orders (reassign, cancel), payments and refunds, reports,
  customers, business settings. Money screens and price changes are owner-only.
- Retailer: open orders with one-tap next step (accept, pack, out for delivery,
  delivered with the customer's code, could not deliver, hand back), cash/UPI
  collection, receiving stock from the farm (good, damaged, short), shop stock
  and wastage, shop details, shop reports.

## Size budget (NFR-025: 20–30 MB installed)

- No map SDK: location comes from the phone GPS plus a typed address.
- No state-management or HTTP framework packages: plain `ChangeNotifier` and `package:http`.
- Release builds use R8 code and resource shrinking and `--split-per-abi`, so each
  phone downloads only its own CPU build. Check the size with
  `flutter build apk --analyze-size --target-platform android-arm64`.

## One-time setup on the laptop (WSL Ubuntu)

1. Flutter 3.47 or newer (the apps use the `material_ui` package):
   https://docs.flutter.dev/get-started/install/linux/android
2. Android SDK command-line tools and Java 17, then `flutter doctor --android-licenses`.
3. From the repository root: `make apps-get apps-check`.

## Build the APKs

```bash
make apks                                                   # uses https://$DOMAIN/api/v1 from .env
make apk-customer API_BASE=https://eggs.example.com/api/v1  # or give the address
```

APKs land in `apps/<app>/build/app/outputs/flutter-apk/`. Most phones need
`app-arm64-v8a-release.apk`; older phones `app-armeabi-v7a-release.apk`.

### Testing against the laptop

The phone must reach the laptop over Wi-Fi, and the laptop's bootstrap
certificate is self-signed, so use a debug build:

```bash
cd apps/customer_app
flutter run --dart-define=API_BASE=https://<laptop-wifi-ip>/api/v1 --dart-define=ALLOW_SELF_SIGNED=true
```

`ALLOW_SELF_SIGNED` is ignored in release builds. Release builds always check
the certificate, so use the real domain with Let's Encrypt (`make ssl`).

## Release signing (before giving APKs to real users)

Create one upload key and keep it safe outside the repository. Losing it means
users cannot update the app.

```bash
keytool -genkey -v -keystore ~/keys/farm2home.jks -keyalg RSA -keysize 2048 -validity 10000 -alias farm2home
```

Then create `apps/customer_app/android/key.properties` and
`apps/business_app/android/key.properties` (both are git-ignored):

```properties
storePassword=...
keyPassword=...
keyAlias=farm2home
storeFile=/home/akash/keys/farm2home.jks
```

Without `key.properties` release APKs are signed with the debug key, which is
fine for testing only.

## Push notifications (optional)

Create a Firebase project, add two Android apps with the package names
`com.farm2home.farm2home_customer` and `com.farm2home.farm2home_business`, and
put each `google-services.json` in `apps/<app>/android/app/` (git-ignored). The
backend needs `FCM_PROJECT_ID` and `FCM_CREDENTIALS_FILE` in `.env`. Without the
file the apps still build and work, using the in-app notification list.

## Online payment

Set `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET` and `RAZORPAY_WEBHOOK_SECRET` in `.env`.
The app gets the key id from the backend, so changing keys needs no new APK.

## Browser preview (laptop testing only)

Needs the backend running (`make up`). Then:

    make preview      # builds both apps for web and starts the apps-web container
    make otp          # shows the latest OTP codes from the backend log

- Customer app: http://localhost:8081/customer/
- Business app: http://localhost:8081/business/

Razorpay online payment does not work in the browser; use COD. Push notifications are off on web.
