# از نظر کاربران تا طراحی کیبورد

نمونهٔ بررسی شامل توضیحات و نظرهای قابل‌مشاهدهٔ عمومی در صفحهٔ آمریکای پنج برنامه در App Store اپل است. این یک بررسی کیفی است. ترتیب و متن نظرهای نمایش‌داده‌شده تغییر می‌کند و نمونه نمایندهٔ همهٔ کاربران نیست. ستون میانی برداشت از نظرهاست و ستون آخر تصمیم این پروژه را نشان می‌دهد.

| برنامه و نمونهٔ نظر | نکتهٔ مثبت یا مشکل گزارش‌شده | نتیجه در واژه‌کلید |
|---|---|---|
| [Letterly](https://apps.apple.com/us/app/letterly-voice-to-clear-text/id6464049772) — High value and constantly improving | تبدیل گفتار به نوشته و ثبات بازنویسی ارزشمند است. تغییر بیش از حد جمله‌ها برای نویسنده آزاردهنده است. | خروجی خام قبل از ویرایش در اپ می‌آید. اصلاح، رسمی‌سازی و کوتاه‌سازی جدا هستند. اعمال نتیجه به تأیید نیاز دارد. |
| [Gboard](https://apps.apple.com/us/app/gboard-the-google-keyboard/id1091700242) — Bugs | تشخیص واژه‌های هم‌آوا مفید بوده است. قطع دیکته در مکث، گیر کردن ضبط و دشواری جابه‌جایی کیبورد گزارش شده است. | ضبط دارای مکث و ادامه، توقف دستی و تلاش دوباره است. دکمهٔ موج صدا ثابت است و وقتی سیستم نیاز داشته باشد کرهٔ زمین در پنل‌ها هم دیده می‌شود. |
| [SwiftKey](https://apps.apple.com/us/app/microsoft-swiftkey-ai-keyboard/id911813648) — Must have و Better than the worst | تکمیل سریع کلمه به صرفه‌جویی در وقت کمک کرده است. دسترسی دشوار به ویرگول و یکپارچگی ضعیف کلیپ‌بورد از انتقادها بوده‌اند. | ویرگول و نقطه در ردیف اصلی، پیشنهاد واژه، واژه‌های شخصی اختیاری و مدیریت مستقیم کلیپ‌ها. یادگیری پنهانی از تایپ انجام نمی‌شود. |
| [Grammarly](https://apps.apple.com/us/app/grammarly-ai-writing-keyboard/id1158877342) — The review of Grammarly | اصلاح غلط‌ها مفید است ولی تشخیص اشتباه واژه‌های درست و درخواست Full Access دغدغه ایجاد کرده است. | تایپ پایه بدون دسترسی کامل، اصلاح خودکار پیش‌فرض خاموش، واژه‌های محافظت‌شدهٔ کاربر و بازگرداندن با حذف. |
| [Wispr Flow](https://apps.apple.com/us/app/wispr-flow-ai-dictation/id6497229487) — Work More Efficiently و نظر کاربر EarlyFreak | استفاده در چند اپ ارزشمند است. رفت‌وبرگشت بین اپ‌ها و کار با کیبورد سخت‌افزاری iPad می‌تواند دشوار باشد. | متن ارسالی در افزونه برای درج مجدد در دسترس است و ویرایشگر ابزار کپی دارد. رفت‌وبرگشت برای ضبط همچنان لازم است. پشتیبانی اختصاصی کیبورد سخت‌افزاری آزمایش نشده است. |

## مرزهای فنی اپل

- [کیبورد سفارشی و محدودیت میکروفون](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html)
- [سطح دسترسی و خواندن فضای مشترک](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)
- [تعامل با متن](https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards) و [متن انتخاب‌شده](https://developer.apple.com/documentation/uikit/uitextdocumentproxy/selectedtext)
- [مدل زبانی محلی اپل](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel)

## میکروفون Letterly روی آیفون چطور کار می‌کند؟

[راهنمای کیبورد Letterly](https://help.letterly.app/keyboard/) شروع ضبط، توقف، لغو و درج متن در محل نشانگر را توضیح می‌دهد. [راهنمای راه‌اندازی](https://help.letterly.app/set-up-dictation/) هم به دسترسی میکروفون در اپ و فعال‌سازی Full Access برای افزونه اشاره می‌کند. طبق [توضیح جابه‌جایی بین اپ‌ها](https://help.letterly.app/dictation-switches-to-letterly/)، هنگام شروع دیکته ممکن است آیفون لحظه‌ای وارد Letterly شود و به اپ مقصد برگردد. در [یادداشت‌های انتشار](https://letterly.app/updates/) تنظیم زمان آماده‌بودن میکروفون هم آمده است.

محدودیت میکروفون مربوط به فرایند افزونه است. می‌توان دکمه‌ها و وضعیت ضبط را در کیبورد نشان داد، مسئولیت دسترسی به میکروفون را به اپ اصلی سپرد و متن نهایی را از طریق رابط کیبورد درج کرد. اپل در [مستندات ضبط صدا](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/record) توضیح می‌دهد که برای ادامهٔ ضبط فعال هنگام رفتن اپ به پس‌زمینه، باید حالت پس‌زمینهٔ audio تعریف شود. روش دقیق ارتباط داخلی Letterly و بازگشت بین اپ‌ها در این راهنماها منتشر نشده است.

در نسخهٔ ۰٫۱ واژه‌کلید ضبط در اپ انجام می‌شود و هنگام رفتن به پس‌زمینه مکث می‌کند. پنل موج صدا آخرین متن ارسالی را برای درج نشان می‌دهد. این نسخه از کیبورد ضبط پس‌زمینه را کنترل نمی‌کند.
