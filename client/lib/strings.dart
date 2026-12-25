import 'package:flutter/widgets.dart';

/// Every text of the app: key -> [Arabic, English].
const texts = <String, List<String>>{
  'app': ['إنسولينك', 'Insulink'],
  'language': ['English', 'العربية'],
  'connecting': ['جارٍ الاتصال بالخادم…', 'Connecting to the server…'],
  'retry': ['إعادة المحاولة', 'Try again'],
  'cancel': ['إلغاء', 'Cancel'],
  'ok': ['حسنًا', 'OK'],
  'add': ['إضافة', 'Add'],
  'remove': ['إزالة', 'Remove'],
  'required': ['هذا الحقل مطلوب', 'This field is required'],
  'bad_number': ['أدخل رقمًا من {a} إلى {b}', 'Enter a number from {a} to {b}'],

  // account
  'sign_in': ['تسجيل الدخول', 'Sign in'],
  'sign_up': ['إنشاء حساب', 'Create account'],
  'to_sign_up': ['ليس لديك حساب؟ أنشئ حسابًا', 'No account yet? Create one'],
  'to_sign_in': ['لديك حساب؟ سجّل الدخول', 'Already have an account? Sign in'],
  'sign_out': ['تسجيل الخروج', 'Sign out'],
  'email': ['البريد الإلكتروني', 'Email'],
  'password': ['كلمة المرور', 'Password'],
  'bad_email': ['أدخل بريدًا إلكترونيًا صحيحًا', 'Enter a valid email address'],
  'short_password': ['8 أحرف على الأقل', 'At least 8 characters'],
  'check_email': [
    'أرسلنا رابط تأكيد إلى بريدك الإلكتروني. افتحه ثم سجّل الدخول.',
    'We sent a confirmation link to your email. Open it, then sign in.'
  ],
  'patients_only': [
    'هذا التطبيق للمرضى. لوحة الطبيب ستكون على الويب.',
    'This app is for patients. The physician dashboard will be on the web.'
  ],
  'your_profile': ['ملفك الشخصي', 'Your profile'],
  'full_name': ['الاسم الكامل', 'Full name'],
  'consent_title': ['الموافقة على معالجة البيانات', 'Consent to data processing'],
  'consent_text': [
    'يحفظ إنسولينك قراءات السكر والوجبات والإنسولين والرياضة والملاحظات التي تدخلها، ليعرضها لك. '
        'لا يراها أي طبيب إلا إذا انضممت إليه برمز منه ووافقت على المشاركة. '
        'إنسولينك لا يحسب جرعات الإنسولين ولا يحل محل طبيبك أو خدمات الطوارئ.',
    'Insulink stores the glucose readings, meals, insulin, exercise and notes you enter, to show them to you. '
        'No physician sees them unless you join that physician with a code and agree to share. '
        'Insulink does not calculate insulin doses and does not replace your physician or emergency services.'
  ],
  'consent_agree': ['أوافق على معالجة بياناتي الصحية', 'I agree to the processing of my health data'],
  'continue': ['متابعة', 'Continue'],

  // home
  'hello': ['مرحبًا {a}', 'Hello {a}'],
  'last_reading': ['آخر قراءة', 'Last reading'],
  'no_recent': ['لا توجد قراءات اليوم أو أمس', 'No readings today or yesterday'],
  'new_reading': ['قراءة جديدة', 'New reading'],
  'timeline': ['السجل اليومي', 'Timeline'],
  'care_plan': ['خطة المتابعة', 'Care plan'],
  'no_plan': ['لست منضمًا إلى طبيب بعد.', 'You have not joined a physician yet.'],

  // join
  'join': ['الانضمام إلى طبيبي', 'Join my physician'],
  'join_help': ['أدخل الرمز المكوّن من 8 خانات الذي أعطاك إياه طبيبك.', 'Enter the 8-character code your physician gave you.'],
  'code': ['الرمز', 'Code'],
  'bad_code': ['الرمز من 8 خانات', 'The code has 8 characters'],
  'show_plan': ['عرض الخطة', 'Show the plan'],
  'physician': ['الطبيب', 'Physician'],
  'care_until': ['مدة المتابعة', 'Care period'],
  'until': ['حتى {a}', 'Until {a}'],
  'open_ended': ['بدون تاريخ انتهاء', 'No end date'],
  'delivery': ['إرسال بياناتك', 'Your data is sent'],
  'd_realtime': ['فورًا', 'Immediately'],
  'd_daily': ['يوميًا الساعة {t}', 'Every day at {t}'],
  'd_days': ['{d} الساعة {t}', '{d} at {t}'],
  'critical_now': ['القراءات الحرجة تصل إلى الطبيب فورًا.', 'Critical readings reach the physician immediately.'],
  'price': ['سعر المتابعة', 'Follow-up price'],
  'no_price': ['لم يحدد الطبيب سعرًا', 'No price set by the physician'],
  'per_month': ['{a} شهريًا', '{a} per month'],
  'per_week': ['{a} أسبوعيًا', '{a} per week'],
  'per_care_period': ['{a} لكامل مدة المتابعة', '{a} for the whole care period'],
  'price_waiting': ['السعر الجديد بانتظار موافقتك', 'The new price is waiting for your approval'],
  'join_agree': [
    'أوافق على الخطة والسعر، وعلى مشاركة بياناتي الصحية مع هذا الطبيب',
    'I accept the plan and the price, and agree to share my health data with this physician'
  ],
  'joined': ['تم الانضمام إلى {a}', 'You joined {a}'],

  // reading
  'glucose': ['السكر', 'Glucose'],
  'meter_shows': ['الجهاز يعرض', 'The meter shows'],
  'm_number': ['رقم', 'A number'],
  'date_time': ['التاريخ والوقت', 'Date and time'],
  'context': ['وقت القياس', 'When was it?'],
  'suggested': ['مقترح حسب الوقت، ويمكنك تغييره', 'Suggested from the time; you can change it'],
  'fasting': ['صائم', 'Fasting'],
  'pre_meal': ['قبل الأكل', 'Before a meal'],
  'post_meal': ['بعد الأكل', 'After a meal'],
  'bedtime': ['قبل النوم', 'Bedtime'],
  'night': ['أثناء الليل', 'Night'],
  'other': ['وقت آخر', 'Other'],
  'optional': ['إضافات اختيارية', 'Optional details'],
  'meal': ['وجبة', 'Meal'],
  'meals': ['الوجبات', 'Meals'],
  'food': ['ماذا أكلت؟', 'What did you eat?'],
  'portion': ['الكمية (مثل: صحن واحد)', 'Portion (for example: 1 plate)'],
  'carbs': ['الكربوهيدرات (غرام)', 'Carbohydrates (g)'],
  'grams': ['{a} غ كربوهيدرات', '{a} g carbs'],
  'exercise': ['رياضة', 'Exercise'],
  'exercise_type': ['نوع الرياضة', 'Type of exercise'],
  'minutes': ['المدة (دقائق)', 'Duration (minutes)'],
  'min': ['{a} دقيقة', '{a} min'],
  'intensity': ['الشدة', 'Intensity'],
  'low': ['خفيفة', 'Light'],
  'moderate': ['متوسطة', 'Moderate'],
  'high': ['شديدة', 'Hard'],
  'insulin': ['إنسولين', 'Insulin'],
  'insulin_taken': ['إنسولين أخذته', 'Insulin you took'],
  'kind': ['النوع', 'Type'],
  'rapid': ['سريع المفعول', 'Rapid-acting'],
  'basal': ['قاعدي (طويل المفعول)', 'Basal (long-acting)'],
  'units': ['الوحدات', 'Units'],
  'n_units': ['{a} وحدة', '{a} units'],
  'time': ['الوقت', 'Time'],
  'notes': ['ملاحظات', 'Notes'],
  'medical_note': ['ملاحظة طبية (مرض، دواء، أعراض)', 'Medical note (illness, medicine, symptoms)'],
  'save': ['حفظ', 'Save'],
  'saved': ['تم حفظ القراءة', 'Reading saved'],
  'sure': ['هل أنت متأكد؟', 'Are you sure?'],
  'sure_text': ['القيمة {a} غير معتادة. تأكد من الرقم على الجهاز.', '{a} is unusual. Please check the number on your meter.'],
  'yes_save': ['نعم، احفظ', 'Yes, save'],
  'critical_text': [
    'هذه قراءة حرجة. إذا شعرت بتوعك فاتصل بطبيبك أو بالطوارئ.',
    'This is a critical reading. If you feel unwell, contact your physician or emergency services.'
  ],
  'doctor_says': ['تعليمات من طبيبك', 'Instruction from your physician'],
  'set_on': ['{a} · {b}', '{a} · {b}'],
  'leave': ['الخروج دون حفظ؟', 'Leave without saving?'],
  'leave_yes': ['خروج', 'Leave'],

  // status, always shown as icon + text
  's_very_low': ['منخفض جدًا', 'Very low'],
  's_low': ['منخفض', 'Low'],
  's_high': ['مرتفع', 'High'],
  's_very_high': ['مرتفع جدًا', 'Very high'],
  's_post_meal': ['مرتفع بعد الأكل', 'High after a meal'],

  // timeline
  'all': ['الكل', 'All'],
  'readings': ['القراءات', 'Readings'],
  'today': ['اليوم', 'Today'],
  'previous_day': ['اليوم السابق', 'Previous day'],
  'next_day': ['اليوم التالي', 'Next day'],
  'nothing': ['لا يوجد شيء مسجل في هذا اليوم', 'Nothing recorded on this day'],
  'src_text': ['كتابة', 'Typed'],
  'src_voice': ['صوت', 'Voice'],
  'src_photo': ['صورة', 'Photo'],

  // errors, by the code the server sends
  'e_network': ['تعذر الاتصال بالخادم. تحقق من الإنترنت.', 'The server could not be reached. Check your connection.'],
  'e_unknown': ['حدث خطأ. حاول مرة أخرى.', 'Something went wrong. Please try again.'],
  'e_signed_out': ['انتهت الجلسة. سجّل الدخول من جديد.', 'Your session has ended. Please sign in again.'],
  'e_invalid_credentials': ['البريد الإلكتروني أو كلمة المرور غير صحيحة.', 'Wrong email or password.'],
  'e_email_not_confirmed': ['افتح رابط التأكيد في بريدك أولًا.', 'Open the confirmation link in your email first.'],
  'e_user_already_exists': ['يوجد حساب بهذا البريد. سجّل الدخول.', 'This email already has an account. Sign in.'],
  'e_weak_password': ['كلمة المرور ضعيفة.', 'This password is too weak.'],
  'e_code_invalid': ['الرمز غير صحيح أو مستخدم أو منتهي الصلاحية.', 'This code is not valid, already used or expired.'],
  'e_already_linked': ['لديك خطة متابعة فعالة مع طبيب.', 'You already have an active care plan with a physician.'],
  'e_typing_error': ['هذه القيمة غير ممكنة. أعد إدخالها.', 'This value is not possible. Please re-enter it.'],
  'e_time_in_future': ['وقت القراءة في المستقبل. تحقق من الوقت.', 'The reading time is in the future. Please check it.'],
  'e_time_too_old': ['لا يمكن إضافة قراءات أقدم من 30 يومًا.', 'Readings older than 30 days cannot be added.'],
};

/// Texts in the current language: `S.of(context)('save')`, with values: `s('hello', {'a': name})`.
class S {
  const S(this.lang);
  final String lang;

  static S of(BuildContext context) => S(Localizations.localeOf(context).languageCode);

  String call(String key, [Map<String, String> values = const {}]) {
    var text = texts[key]![lang == 'ar' ? 0 : 1];
    values.forEach((k, v) => text = text.replaceAll('{$k}', v));
    return text;
  }

  /// The server's code decides the text, so errors are in the patient's language too.
  String error(String code) => this(texts.containsKey('e_$code') ? 'e_$code' : 'e_unknown');
}
