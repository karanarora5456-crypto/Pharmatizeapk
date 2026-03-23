# StockPharm360 — Flutter Mobile APK
## Pixel-accurate to your web screenshots, optimized for Android phones

---

## 📱 What's fixed vs previous version
- ✅ Drawer (hamburger sidebar) instead of side-by-side layout — works on all phone sizes
- ✅ All stat cards use 2-column grid — no overflow on small screens
- ✅ Tables are horizontally scrollable — no clipping
- ✅ Proper SafeArea for notch/status bar
- ✅ Font sizing adjusted for mobile (10–16px range)
- ✅ Active sidebar item matches exact lime-green color from screenshots
- ✅ Stat cards have colored top-border matching your web app
- ✅ All 13 screens implemented matching reference screenshots

---

## 🚀 Build Steps

### 1. Supabase Setup
Run `supabase_schema.sql` from the previous package in your Supabase SQL Editor.

### 2. Add your credentials
In `lib/main.dart`, line 11–12:
```dart
const _sbUrl  = 'https://YOUR_PROJECT.supabase.co';
const _sbAnon = 'YOUR_ANON_KEY';
```

### 3. Install Flutter & dependencies
```bash
# Install Flutter 3.10+ from flutter.dev
flutter --version

cd stockpharm360
flutter pub get
```

### 4. Build debug APK (for testing)
```bash
flutter build apk --debug
# → build/app/outputs/flutter-apk/app-debug.apk
```

### 5. Build release APK
```bash
# One-time: create signing key
keytool -genkey -v -keystore ~/sp360.keystore \
  -alias sp360 -keyalg RSA -keysize 2048 -validity 10000

# Create android/key.properties
echo "storePassword=YOUR_PASSWORD
keyPassword=YOUR_PASSWORD  
keyAlias=sp360
storeFile=/home/USER/sp360.keystore" > android/key.properties

# Build
flutter build apk --release
# → build/app/outputs/flutter-apk/app-release.apk
```

---

## 📁 Structure
```
lib/
├── main.dart                  ← App entry + AppDrawer (sidebar)
├── theme/t.dart               ← All colors, fonts, shared widgets
└── screens/
    ├── dashboard_screen.dart  ← Dashboard
    └── all_screens.dart       ← All 12 other screens
```

---

## 🎨 Design Tokens (matching your web app)
| Token | Value | Usage |
|-------|-------|-------|
| `sidebarBg` | `#0D2318` | Dark green sidebar |
| `sidebarActive` | `#B5E62D` | Lime-green active item |
| `green` | `#4ECA9D` | Brand teal green |
| `cardBorderBlue` | `#4A88D0` | Stat card top border |
| `cardBorderRed` | `#E25555` | Stat card top border |
| `cardBorderOrange` | `#F0902E` | Stat card top border |

---

## 📐 Mobile Alignment Fixes
| Problem | Fix Applied |
|---------|-------------|
| Side-by-side layout on phone | Drawer navigation |
| Stat cards overflowing | 2-column GridView |
| Tables clipping | `SingleChildScrollView(scrollDirection: Axis.horizontal)` |
| Text too large | Font sizes 10–16px |
| No safe area | `SafeArea` wrapping |
| Fixed widths breaking layout | `Expanded`/`Flexible` everywhere |
