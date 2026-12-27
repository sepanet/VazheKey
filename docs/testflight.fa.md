# انتشار آزمایشی VazheKey با GitHub Actions

[تست‌های iOS](https://github.com/sepanet/VazheKey/actions/workflows/ios.yml) برای پوش و درخواست ادغام اجرا می‌شوند. [انتشار TestFlight](https://github.com/sepanet/VazheKey/actions/workflows/testflight.yml) دستی است. اجرای عادی تست به کلید اپل دسترسی ندارد. انتشار فقط از شاخهٔ main انجام می‌شود.

## یک بار در Apple Developer

۱. عضویت فعال Apple Developer Program و دسترسی به [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list) لازم است. دو App ID صریح و گروه زیر را بررسی یا ثبت کنید. اگر از قبل شناسهٔ دیگری برای اپ دارید، همان شناسه را در بخش بعدی تنظیم کنید.

| مورد | مقدار پیش‌فرض |
|---|---|
| اپ اصلی | `com.sepanet.VazheKey` |
| افزونهٔ کیبورد | `com.sepanet.VazheKey.keyboard` |
| App Group مشترک | `group.com.sepanet.VazheKey` |

۲. App Groups را برای هر دو App ID فعال کنید و همان گروه را به هر دو اختصاص دهید. پروژه گروه Keychain مشترک را با پیشوند خود تیم می‌سازد. قابلیت امضای خودکار باید برای تیم مجاز باشد.

۳. در [App Store Connect](https://appstoreconnect.apple.com/apps) برای iOS یک New App با Bundle ID اپ اصلی بسازید. افزونه داخل همان اپ است. نام، زبان و SKU را در حساب خودتان تعیین کنید. قراردادهایی که به پذیرش صاحب حساب نیاز دارند باید در اپل تکمیل شده باشند.

۴. در Users and Access → Integrations → App Store Connect API یک **Team Key** برای CI انتخاب یا ایجاد کنید. نقش و دسترسی تیم باید امکان آپلود، مدیریت پروفایل‌ها و امضای توزیع با گواهی مدیریت‌شدهٔ اپل را پوشش دهد. کلید شخصی فاقد Issuer ID برای این گردش کار مناسب نیست. حداقل مجوزهای لازم را به کار ببرید.

## یک بار در GitHub

در [Actions secrets](https://github.com/sepanet/VazheKey/settings/secrets/actions) گزینهٔ New repository secret را برای هر یک از چهار مقدار زیر بزنید. محتویات کلید را فقط در GitHub ثبت کنید. آن را در مخزن، چت، اسکرین‌شات یا گزارش خطا نگذارید.

| نام | مقدار |
|---|---|
| `APPLE_TEAM_ID` | Team ID ده‌کاراکتری از Membership در Apple Developer |
| `ASC_KEY_ID` | Key ID کلید تیم در App Store Connect |
| `ASC_ISSUER_ID` | Issuer ID کلید تیم، با قالب UUID |
| `ASC_PRIVATE_KEY` | محتوای کامل و چندخطی فایل p8 شامل سطرهای BEGIN و END، بدون تبدیل به Base64 |

اگر Bundle ID اپ اصلی متفاوت است، در [Actions variables](https://github.com/sepanet/VazheKey/settings/variables/actions) متغیر `APPLE_BUNDLE_ID` را به مقدار واقعی تغییر دهید. نام افزونه و گروه از همین مقدار ساخته می‌شوند. برای محدود کردن دسترسی کلیدها، تغییرات workflow و شاخهٔ main را به افراد مورد اعتماد محدود کنید.

## ارسال هر نسخه

در [TestFlight](https://github.com/sepanet/VazheKey/actions/workflows/testflight.yml) روی Run workflow کلیک و شاخهٔ main را انتخاب کنید. اگر GitHub از کمبود ظرفیت مک‌های ARM خبر داد، در اجرای بعدی برای macos_runner گزینهٔ macos-26-intel را انتخاب کنید. هر دو گزینه نسخهٔ مخصوص آیفون می‌سازند. گردش کار ابتدا تنظیمات را بررسی می‌کند. سپس تست‌های Swift و ساخت شبیه‌ساز را روی همان کامیت اجرا می‌کند.

در صورت موفقیت، روی مک موقت گیت‌هاب اپ و افزونه را برای دستگاه واقعی آرشیو می‌کند. در این مرحله گواهی Apple Development جدید درخواست نمی‌شود. دسترسی‌های App Group و Keychain برای هر دو هدف در آرشیو موقت ثبت و بررسی می‌شوند. در مرحلهٔ خروجی گرفتن، Xcode با امضای خودکار توزیع و کلید تیم، پروفایل‌ها و امضای مورد نیاز انتشار را مدیریت می‌کند. فایل موقت کلید بعد از اجرای اسکریپت پاک می‌شود.

اگر GitHub مرحلهٔ «Sign and upload to App Store Connect» را به علت محدودیت پرداخت یا بودجه شروع نکرد، صاحب حساب باید در Billing & plans وضعیت پرداخت و بودجهٔ Actions را بررسی کند. پس از رفع محدودیت، از صفحهٔ همان اجرا «Re-run failed jobs» را بزنید تا فقط مرحلهٔ ناموفق اجرا شود. نیازی به ایجاد مجدد کلید اپل یا ساخت دوبارهٔ مراحل موفق نیست.

شمارهٔ بیلد از شمارهٔ اجرا و نوبت تکرار آن ساخته می‌شود. در انتها Xcode آرشیو را به App Store Connect آپلود می‌کند. پردازش اپل ممکن است زمان ببرد. پس از پردازش، در بخش TestFlight وضعیت انطباق صادراتی و گروه تست داخلی را بررسی کنید. در نسخهٔ فعلی، مقدار بولی `ITSAppUsesNonExemptEncryption` در `Config/App.plist` برابر `false` است. این مقدار برای استفادهٔ فعلی از امکانات سیستم تنظیم شده است. در صورت افزودن رمزنگاری جدید یا تغییر وابستگی‌ها، اظهارنامه و تست مقدار کلید را بازبینی کنید. انتشار عمومی، دعوت تستر و ارسال به بررسی خارجی خودکار نیست.

اگر مرحلهٔ آماده‌سازی نام تنظیمات گمشده را نشان داد، آن موارد را به Repository Secrets اضافه کنید و اجرای جدید بسازید. اگر Xcode خطای signing داد، ابتدا اتصال App Group به هر دو شناسه، اختیارات کلید برای Cloud Managed Distribution و پروفایل‌های تیم را بررسی کنید. خطای نبود رکورد اپ به‌طور معمول با مطابقت دادن Bundle ID و رکورد App Store Connect رفع می‌شود.

- [راهنمای کلیدهای API اپل](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api)
- [گواهی‌های مدیریت‌شدهٔ اپل](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/)
- [راهنمای آپلود بیلد](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)

## پیگیری نتیجهٔ پردازش

پس از آپلود می‌توانید در [TestFlight status](https://github.com/sepanet/VazheKey/actions/workflows/testflight-status.yml) شاخهٔ main و شمارهٔ بیلد، مثلاً 4.1، را انتخاب کنید. نتیجهٔ پردازش اپل و وضعیت تست داخلی و خارجی در خلاصهٔ اجرا می‌آید. این گردش کار فقط اطلاعات بیلد را می‌خواند و بیلد تازه‌ای نمی‌فرستد.
