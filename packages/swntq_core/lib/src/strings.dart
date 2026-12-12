import 'package:flutter/widgets.dart';

/// Arabic and English UI text. Arabic is the default; the app follows the phone's language.
/// Kept as a simple map so translators can edit one file; move to ARB files when the copy grows.
class S {
  S(this.lang);
  final String lang;

  static S of(BuildContext context) => S(Localizations.localeOf(context).languageCode == 'en' ? 'en' : 'ar');
  bool get isArabic => lang == 'ar';

  String t(String key) => (_text[key]?[lang]) ?? _text[key]?['en'] ?? key;

  /// Translates a backend error code, falling back to the server's message.
  String error(String code, String fallback) => _text['err.$code']?[lang] ?? fallback;

  static const _text = <String, Map<String, String>>{
    'app.customer': {'ar': 'سونتك', 'en': 'SWNTQ'},
    'app.merchant': {'ar': 'سونتك للتجار', 'en': 'SWNTQ Business'},
    'signin.title': {'ar': 'أدخل رقم موبايلك', 'en': 'Enter your mobile number'},
    'signin.phone': {'ar': 'رقم الموبايل', 'en': 'Mobile number'},
    'signin.send': {'ar': 'أرسل الكود', 'en': 'Send code'},
    'signin.code': {'ar': 'الكود المرسل في رسالة', 'en': 'Code from SMS'},
    'signin.verify': {'ar': 'تأكيد', 'en': 'Verify'},
    'signin.devcode': {'ar': 'كود التجربة', 'en': 'Test code'},
    'profile.name': {'ar': 'الاسم بالكامل', 'en': 'Full name'},
    'pin.create': {'ar': 'اختر رقمًا سريًا من ٦ أرقام', 'en': 'Choose a 6-digit PIN'},
    'pin.confirm': {'ar': 'أعد إدخال الرقم السري', 'en': 'Enter the PIN again'},
    'pin.enter': {'ar': 'أدخل رقمك السري للتأكيد', 'en': 'Enter your PIN to confirm'},
    'pin.mismatch': {'ar': 'الرقمان غير متطابقين', 'en': 'PINs do not match'},
    'common.continue': {'ar': 'متابعة', 'en': 'Continue'},
    'common.cancel': {'ar': 'إلغاء', 'en': 'Cancel'},
    'common.retry': {'ar': 'حاول مرة أخرى', 'en': 'Try again'},
    'common.done': {'ar': 'تم', 'en': 'Done'},
    'common.signout': {'ar': 'تسجيل الخروج', 'en': 'Sign out'},
    'wallet.balance': {'ar': 'رصيدك', 'en': 'Your balance'},
    'wallet.topup': {'ar': 'اشحن', 'en': 'Top up'},
    'wallet.pay': {'ar': 'امسح وادفع', 'en': 'Scan & pay'},
    'wallet.history': {'ar': 'آخر العمليات', 'en': 'Recent activity'},
    'wallet.empty': {'ar': 'لا توجد عمليات بعد', 'en': 'No activity yet'},
    'topup.title': {'ar': 'شحن المحفظة', 'en': 'Top up wallet'},
    'topup.amount': {'ar': 'المبلغ بالجنيه', 'en': 'Amount in EGP'},
    'topup.method': {'ar': 'طريقة الشحن', 'en': 'Method'},
    'topup.POST_OFFICE_CASH': {'ar': 'كاش في مكتب البريد', 'en': 'Cash at a post office'},
    'topup.CARD': {'ar': 'بطاقة بنكية', 'en': 'Bank card'},
    'topup.BANK_TRANSFER': {'ar': 'تحويل بنكي', 'en': 'Bank transfer'},
    'topup.done': {'ar': 'تم الشحن', 'en': 'Top-up complete'},
    'topup.pending': {'ar': 'جارٍ التأكيد مع البريد المصري، سنخطرك', 'en': 'Confirming with Egypt Post. We will notify you'},
    'topup.failed': {'ar': 'لم يتم الشحن', 'en': 'Top-up failed'},
    'scan.title': {'ar': 'امسح كود التاجر', 'en': 'Scan the merchant code'},
    'pay.to': {'ar': 'الدفع إلى', 'en': 'Paying'},
    'pay.amount': {'ar': 'المبلغ', 'en': 'Amount'},
    'pay.confirm': {'ar': 'ادفع', 'en': 'Pay'},
    'pay.success': {'ar': 'تم الدفع', 'en': 'Payment complete'},
    'pay.newBalance': {'ar': 'رصيدك الآن', 'en': 'New balance'},
    'merchant.register': {'ar': 'سجّل نشاطك التجاري', 'en': 'Register your business'},
    'merchant.name': {'ar': 'اسم النشاط', 'en': 'Business name'},
    'merchant.category': {'ar': 'النوع', 'en': 'Category'},
    'merchant.iban': {'ar': 'رقم الحساب للتحويل (IBAN)', 'en': 'Payout account (IBAN)'},
    'merchant.charge': {'ar': 'تحصيل', 'en': 'Charge'},
    'merchant.today': {'ar': 'مبيعات اليوم', 'en': "Today's sales"},
    'merchant.pending': {'ar': 'تحت التسوية', 'en': 'Settling tonight'},
    'merchant.available': {'ar': 'جاهز للتحويل', 'en': 'Ready for payout'},
    'merchant.staticQr': {'ar': 'كود المحل الثابت', 'en': 'Shop QR code'},
    'merchant.staticQrHint': {'ar': 'اطبعه وضعه على الكاشير؛ العميل يكتب المبلغ', 'en': 'Print it for the counter; customers type the amount'},
    'merchant.showQr': {'ar': 'اطلب من العميل مسح الكود', 'en': 'Ask the customer to scan'},
    'merchant.waiting': {'ar': 'في انتظار الدفع…', 'en': 'Waiting for payment…'},
    'merchant.received': {'ar': 'تم استلام الدفع', 'en': 'Payment received'},
    'merchant.expired': {'ar': 'انتهت صلاحية الكود', 'en': 'Code expired'},
    'merchant.payments': {'ar': 'المدفوعات', 'en': 'Payments'},
    'merchant.fee': {'ar': 'العمولة', 'en': 'Fee'},
    'merchant.note': {'ar': 'ملاحظة (مثل رقم الطاولة)', 'en': 'Note (e.g. table number)'},
    'cat.RESTAURANT': {'ar': 'مطعم', 'en': 'Restaurant'},
    'cat.CAFE': {'ar': 'كافيه', 'en': 'Café'},
    'cat.GROCERY': {'ar': 'بقالة / سوبر ماركت', 'en': 'Grocery'},
    'cat.PHARMACY': {'ar': 'صيدلية', 'en': 'Pharmacy'},
    'cat.RETAIL': {'ar': 'محل تجزئة', 'en': 'Retail shop'},
    'cat.SERVICES': {'ar': 'خدمات', 'en': 'Services'},
    'cat.OTHER': {'ar': 'أخرى', 'en': 'Other'},
    'tx.TOPUP': {'ar': 'شحن', 'en': 'Top-up'},
    'tx.PAYMENT': {'ar': 'دفع', 'en': 'Payment'},
    'err.insufficient_funds': {'ar': 'رصيدك غير كافٍ', 'en': 'Not enough balance'},
    'err.wrong_pin': {'ar': 'الرقم السري غير صحيح', 'en': 'Wrong PIN'},
    'err.pin_locked': {'ar': 'تم إيقاف الدفع مؤقتًا بسبب محاولات خاطئة. حاول بعد ٣٠ دقيقة', 'en': 'Too many wrong PINs. Try again in 30 minutes'},
    'err.invalid_otp': {'ar': 'الكود غير صحيح أو انتهت صلاحيته', 'en': 'The code is wrong or expired'},
    'err.invalid_phone': {'ar': 'أدخل رقم موبايل مصري صحيح', 'en': 'Enter an Egyptian mobile number'},
    'err.intent_not_payable': {'ar': 'هذا الكود لم يعد صالحًا، اطلب كودًا جديدًا', 'en': 'This code is no longer valid. Ask for a new one'},
    'err.limit_per_payment': {'ar': 'المبلغ أعلى من الحد المسموح للعملية', 'en': 'Above your per-payment limit'},
    'err.limit_daily': {'ar': 'تجاوزت حدك اليومي', 'en': 'Above your daily limit'},
    'err.limit_balance': {'ar': 'تجاوزت الحد الأقصى لرصيد المحفظة', 'en': 'Above your wallet balance limit'},
    'err.weak_pin': {'ar': 'اختر رقمًا غير متكرر أو متسلسل', 'en': 'Choose a PIN that is not repeated or sequential'},
    'err.invalid_qr': {'ar': 'هذا ليس كود سونتك', 'en': 'This is not an SWNTQ code'},
    'err.network_error': {'ar': 'لا يوجد اتصال بالإنترنت', 'en': 'No internet connection'},
    'err.network_timeout': {'ar': 'انتهت مهلة الاتصال', 'en': 'The connection timed out'},
    'err.partner_unavailable': {'ar': 'خدمة البريد المصري غير متاحة الآن', 'en': 'Egypt Post is unavailable right now'},
  };
}
