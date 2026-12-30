import 'package:flutter/widgets.dart';

/// Every text of the app: key -> [Arabic, English].
const texts = <String, List<String>>{
  'app': ['إنسولينك', 'Insulink'],
  'language': ['English', 'العربية'],
  'theme_dark': ['الوضع الداكن', 'Dark mode'],
  'theme_light': ['الوضع الفاتح', 'Light mode'],
  'connecting': ['جارٍ الاتصال بالخادم…', 'Connecting to the server…'],
  'retry': ['إعادة المحاولة', 'Try again'],
  'cancel': ['إلغاء', 'Cancel'],
  'ok': ['حسنًا', 'OK'],
  'add': ['إضافة', 'Add'],
  'remove': ['إزالة', 'Remove'],
  'required': ['هذا الحقل مطلوب', 'This field is required'],
  'bad_number': ['أدخل رقمًا من {a} إلى {b}', 'Enter a number from {a} to {b}'],

  // notifications
  'notifications': ['الإشعارات', 'Notifications'],
  'n_unread': ['إشعارات غير مقروءة: {a}', 'Unread notifications: {a}'],
  'n_none': ['لا توجد إشعارات', 'No notifications'],
  'n_new': ['جديد', 'New'],
  'n_read_all': ['تحديد الكل كمقروء', 'Mark all as read'],
  'n_critical_alert': ['قراءة حرجة: {a}', 'Critical reading: {a}'],
  'n_data_delivered': ['وصلت بيانات جديدة: {a}', 'New data delivered: {a}'],
  'n_suggestion_new': ['اقتراح جديد لقيمة ICR أو ISF: {a}', 'New ICR or ISF suggestion: {a}'],
  'n_patient_joined': ['انضم إليك مريض: {a}', 'Patient joined: {a}'],
  'n_price_accepted': ['وافق على السعر الجديد: {a}', 'New price accepted: {a}'],
  'n_therapy_changed': ['حدّث طبيبك قيم ICR أو ISF', 'Your physician updated ICR or ISF'],
  'n_advice_approved': ['أرسل لك طبيبك نصيحة جديدة', 'Your physician sent you new advice'],
  'n_care_plan_changed': ['تغيّرت خطة المتابعة', 'Your care plan was changed'],
  'n_care_plan_ended': ['انتهت خطة المتابعة', 'Your care plan has ended'],
  'n_other': ['يوجد تحديث جديد', 'There is an update'],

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
  'side_phone': ['هذا التطبيق للمرضى. إذا كنت طبيبًا فاستخدم موقع إنسولينك.', 'This app is for patients. Physicians use the Insulink website.'],
  'side_web': ['هذا الموقع للأطباء. إذا كنت مريضًا فاستخدم تطبيق إنسولينك على الهاتف.', 'This website is for physicians. Patients use the Insulink app on their phone.'],
  'use_phone': ['حسابك حساب مريض. استخدم تطبيق إنسولينك على هاتفك.', 'This is a patient account. Please use the Insulink app on your phone.'],
  'use_web': ['حسابك حساب طبيب. افتح موقع إنسولينك في المتصفح.', 'This is a physician account. Please open the Insulink website in a browser.'],
  'specialty': ['التخصص', 'Specialty'],
  'workplace': ['مكان العمل', 'Workplace'],
  'consent_text_physician': [
    'يحفظ إنسولينك اسمك وتخصصك ومكان عملك، ويعرضها للمرضى الذين تعطيهم رمزًا. '
        'إنسولينك يعرض ما يسجله المرضى ولا يشخّص ولا يوصي بعلاج أو بجرعات؛ القرار الطبي لك وحدك.',
    'Insulink stores your name, specialty and workplace, and shows them to patients you give a code to. '
        'Insulink shows what patients record. It does not diagnose or recommend treatment or doses; medical decisions are yours alone.'
  ],
  'consent_agree_physician': ['أوافق على معالجة بياناتي', 'I agree to the processing of my data'],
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

  // check alarms
  'alarms': ['منبّهات الفحص', 'Check alarms'],
  'alarms_help': [
    'اختر أوقات فحص السكر كما اتفقت مع طبيبك. يرن المنبّه كل يوم حتى بدون إنترنت.',
    'Choose your glucose check times as agreed with your physician. The alarm rings every day, even without internet.'
  ],
  'alarms_none': ['لا توجد منبّهات', 'No alarms set'],
  'alarm_add': ['إضافة وقت', 'Add a time'],
  'alarm_title': ['حان وقت الفحص', 'Time for your check'], // no health details: others can see the lock screen
  'alarm_allow': ['السماح', 'Allow'],
  'alarm_blocked': [
    'المنبّهات لن ترن: الإشعارات غير مسموحة. اسمح بها هنا أو من إعدادات الهاتف.',
    'Alarms will not ring: notifications are not allowed. Allow them here or in the phone settings.'
  ],
  'alarm_late': [
    'قد يتأخر المنبّه بضع دقائق. اسمح بالمنبّهات الدقيقة ليرن في وقته.',
    'Alarms may ring late. Allow exact alarms so that they ring on time.'
  ],
  'alarm_failed': ['تعذر ضبط المنبّهات على هذا الهاتف.', 'The alarms could not be set on this phone.'],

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
  'price_accept': ['أوافق على السعر الجديد', 'Accept the new price'],
  'join_agree': [
    'أوافق على الخطة والسعر، وعلى مشاركة بياناتي الصحية مع هذا الطبيب',
    'I accept the plan and the price, and agree to share my health data with this physician'
  ],
  'joined': ['تم الانضمام إلى {a}', 'You joined {a}'],

  // reading
  'glucose': ['السكر', 'Glucose'],
  'how_much_sugar': ['كم قراءة السكر؟', 'What is your glucose?'],
  'meter_shows': ['الجهاز يعرض', 'The meter shows'],
  'm_number': ['رقم', 'A number'],
  'date_time': ['التاريخ والوقت', 'Date and time'],
  'context': ['متى قست؟', 'When was it?'],
  'suggested': ['مقترح حسب الوقت، ويمكنك تغييره', 'Suggested from the time; you can change it'],
  'fasting': ['صائم', 'Fasting'],
  'pre_meal': ['قبل الأكل', 'Before a meal'],
  'post_meal': ['بعد الأكل', 'After a meal'],
  'bedtime': ['قبل النوم', 'Bedtime'],
  'night': ['أثناء الليل', 'Night'],
  'other': ['وقت آخر', 'Other'],
  'optional': ['هل تريد إضافة شيء؟ (اختياري)', 'Anything to add? (optional)'],
  'meal': ['وجبة', 'Meal'],
  'meals': ['الوجبات', 'Meals'],
  'food': ['ماذا أكلت؟', 'What did you eat?'],
  'food_missing': ['غير موجود في القائمة. اكتب الكربوهيدرات بنفسك إذا كنت تعرفها.', 'Not in the list. Enter the carbohydrates yourself if you know them.'],
  'how_many': ['كم أكلت؟', 'How much did you eat?'],
  'food_estimate': ['قيمة تقريبية من جدول الأطعمة. غيّر الرقم إذا كنت تعرفه.', 'An estimate from the food table. Change it if you know better.'],
  'portion': ['الكمية (مثل: صحن واحد)', 'Portion (for example: 1 plate)'],
  'carbs': ['الكربوهيدرات (غرام)', 'Carbohydrates (g)'],
  'grams': ['{a} غ كربوهيدرات', '{a} g carbs'],
  'exercise': ['رياضة', 'Exercise'],
  'exercise_type': ['نوع الرياضة', 'Type of exercise'],
  'minutes': ['المدة (دقائق)', 'Duration (minutes)'],
  'min': ['{a} دقيقة', '{a} min'],
  'x_walk': ['مشي', 'Walking'],
  'x_run': ['جري', 'Running'],
  'x_football': ['كرة قدم', 'Football'],
  'x_bike': ['دراجة', 'Cycling'],
  'x_house': ['أعمال منزلية', 'Housework'],
  'intensity': ['الشدة', 'Intensity'],
  'low': ['خفيفة', 'Light'],
  'moderate': ['متوسطة', 'Moderate'],
  'high': ['شديدة', 'Hard'],
  'insulin': ['إنسولين', 'Insulin'],
  'insulin_question': ['هل أخذت إنسولين؟', 'Did you take insulin?'],
  'insulin_meal': ['هل أخذت جرعة الإنسولين لهذه الوجبة؟', 'Did you take the insulin dose for this meal?'],
  'insulin_extra': ['هل أخذت جرعة إضافية؟ (اختياري)', 'Did you take an extra dose? (optional)'],
  'insulin_extra_add': ['إضافة جرعة إضافية', 'Add an extra dose'],
  'insulin_before': ['سجّلت في آخر 4 ساعات: {a}', 'Recorded in the last 4 hours: {a}'],
  'insulin_none_before': [
    'لا توجد جرعة مسجّلة في آخر 4 ساعات. إذا أخذت جرعة الوجبة، أضفها هنا مع وقتها.',
    'No dose was recorded in the last 4 hours. If you took the dose for the meal, add it here with its time.'
  ],
  'insulin_yes': ['نعم، أخذت', 'Yes, I did'],
  'insulin_no': ['لا، لم آخذ', 'No, I did not'],
  'insulin_answer': ['أجب بنعم أو لا', 'Answer yes or no'],
  'insulin_more': ['إضافة جرعة أخرى', 'Add another dose'],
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

  // voice and photo entry (AI)
  'voice': ['تحدّث', 'Speak'],
  'photo': ['صورة الجهاز', 'Meter photo'],
  'ai_title': ['الصوت والصورة بالذكاء الاصطناعي', 'Voice and photo with AI'],
  'ai_text': [
    'لملء القراءة عنك، يُرسل تسجيلك إلى Groq، ويُرسل نص ما قلته وصورة الجهاز إلى Google Gemini. '
        'وعندما يفتح طبيبك تقريرًا أو يطلب نصائح، تُرسل أرقام قراءاتك ووجباتك وإنسولينك ورياضتك إلى Gemini لكتابة ملخص أو مسودة نصائح لا تصلك إلا بموافقة طبيبك. '
        'لا نرسل اسمك أو بريدك. تعمل هذه الخدمات خارج فلسطين، وقد تستخدم Google ما يصلها عبر الخطة المجانية لتحسين منتجاتها.\n\n'
        'هذه نسخة تجريبية: استخدم بيانات غير حقيقية فقط. يمكنك إيقاف ذلك في أي وقت من الصفحة الرئيسية، والكتابة متاحة دائمًا.',
    'To fill in a reading for you, your recording is sent to Groq, and the text of what you said and the photo of your meter are sent to Google Gemini. '
        'When your physician opens a report or asks for advice, your readings, meals, insulin and exercise are sent to Gemini to write a summary, or to draft advice that reaches you only if your physician approves it. '
        'We do not send your name or email. These services run outside Palestine, and Google may use what it receives on the free plan to improve its products.\n\n'
        'This is a test version: use invented data only. You can turn this off at any time on the home page, and typing always works.'
  ],
  'ai_agree': ['أوافق', 'I agree'],
  'ai_no': ['لا، سأكتب بنفسي', 'No, I will type'],
  'ai_switch': ['استخدام الذكاء الاصطناعي', 'Use AI services'],
  'ai_switch_help': ['للصوت وصورة الجهاز، ولملخص التقرير ومسودات النصائح عند طبيبك', "For voice, meter photos, and your physician's report summary and advice drafts"],
  'voice_help': [
    'قل قيمة السكر ومتى قستها، وما أكلته، والإنسولين الذي أخذته، والرياضة.',
    'Say your glucose value and when you measured it, what you ate, the insulin you took and any exercise.'
  ],
  'recording': ['جارٍ التسجيل', 'Recording'],
  'mic_wait': ['اسمح باستخدام الميكروفون…', 'Please allow the microphone…'],
  'done': ['انتهيت', 'Done'],
  'understanding': ['جارٍ ملء الخانات…', 'Filling in the fields…'],
  'record_again': ['التسجيل من جديد', 'Record again'],
  'type_instead': ['سأكتب بنفسي', 'Type instead'],
  'photo_help': ['صوّر شاشة الجهاز عن قرب وبوضوح، دون أشخاص أو أسماء.', 'Take a close, clear photo of the meter screen, without people or names.'],
  'take_photo': ['التقاط صورة', 'Take a photo'],
  'choose_photo': ['اختيار صورة', 'Choose a photo'],
  'reading_photo': ['جارٍ قراءة الجهاز…', 'Reading the meter…'],
  'ai_filled': ['ملأها الذكاء الاصطناعي. راجعها وصحّحها قبل الحفظ.', 'Filled in by AI. Check and correct it before saving.'],
  'you_said': ['ما سمعناه: “{a}”', 'What we heard: “{a}”'],
  'confirm_save': ['تأكيد وحفظ', 'Confirm and save'],
  'tap_complete': ['اضغط لإكمال المعلومات الناقصة', 'Tap to complete the missing details'],

  // what to check in a draft, by the code the server sends
  'i_missing_value': ['أدخل قيمة السكر.', 'Enter the glucose value.'],
  'i_check_unit': ['هل القيمة بوحدة mg/dL أم mmol/L؟', 'Is this value in mg/dL or mmol/L?'],
  'i_typing_error': ['قيمة السكر هذه غير ممكنة.', 'This glucose value is not possible.'],
  'i_confirm_extreme': ['هذه القيمة غير معتادة. تأكد من الجهاز.', 'This value is unusual. Check your meter.'],
  'i_time_in_future': ['وقت القراءة في المستقبل.', 'The reading time is in the future.'],
  'i_time_too_old': ['القراءة أقدم من 30 يومًا.', 'The reading is older than 30 days.'],
  'i_meter_clock': ['تاريخ الجهاز غير صحيح، فاستُخدم وقت الصورة.', "The meter's date looks wrong, so the time of the photo is used."],
  'i_out_of_range': ['أحد الأرقام غير ممكن وتُرك فارغًا.', 'One number was not possible and was left empty.'],
  'i_missing_carbs': ['أضف الكربوهيدرات للوجبة إن كنت تعرفها.', 'Add the carbohydrates of the meal if you know them.'],
  'i_missing_duration': ['كم دقيقة استمرت الرياضة؟', 'How many minutes did you exercise?'],
  'i_missing_units': ['أدخل وحدات الإنسولين التي أخذتها.', 'Enter the insulin units you took.'],
  'i_missing_kind': ['هل كان الإنسولين سريعًا أم قاعديًا؟', 'Was it rapid or basal insulin?'],
  'i_time_now': ['لم تذكر الوقت، فاستُخدم الوقت الحالي.', 'You did not say when, so the time now is used.'],
  'i_time_photo': ['لم يظهر الوقت على الجهاز، فاستُخدم وقت الصورة.', 'The meter showed no time, so the time of the photo is used.'],
  'i_kept_value': ['قلت {a}، لكن بقيت القيمة الموجودة في النموذج.', 'You said {a}, but the value already in the form was kept.'],
  'i_other': ['راجع الخانات من فضلك.', 'Please check the fields.'],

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
  'part_night': ['الليل', 'Night'],
  'part_morning': ['الصباح', 'Morning'],
  'part_afternoon': ['بعد الظهر', 'Afternoon'],
  'part_evening': ['المساء', 'Evening'],
  'src_text': ['كتابة', 'Typed'],
  'src_voice': ['صوت', 'Voice'],
  'src_photo': ['صورة', 'Photo'],

  // physician dashboard
  'patients': ['المرضى', 'Patients'],
  'add_patient': ['إضافة مريض', 'Add a patient'],
  'no_patients': ['لا يوجد مرضى بعد. أضف مريضًا وأعطه الرمز.', 'No patients yet. Add a patient and give them the code.'],
  'refresh': ['تحديث', 'Refresh'],
  'at_critical': ['حالة حرجة', 'Critical'],
  'at_needs_review': ['بحاجة إلى مراجعة', 'Needs review'],
  'at_stable': ['لا شيء للمراجعة', 'Nothing to review'],
  'at_limits_not_set': ['لم تُحدد الحدود', 'Limits not set'],
  'st_pending': ['بانتظار استخدام الرمز', 'Waiting for the code to be used'],
  'st_ended': ['انتهت المتابعة', 'Care ended'],
  'to_review': ['{a} للمراجعة', '{a} to review'],
  'last_entry': ['آخر إدخال: {a}', 'Last entry: {a}'],
  'no_entries': ['لم تصل بيانات بعد', 'No data received yet'],
  'ends_soon': ['تنتهي المتابعة في {a}', 'Care ends on {a}'],
  'patient_name': ['اسم المريض', 'Patient name'],
  'code_title': ['رمز المريض', 'Code for the patient'],
  'code_help': ['أعطِ هذا الرمز للمريض. يعمل مرة واحدة خلال 7 أيام، ولن يظهر مرة أخرى.', 'Give this code to the patient. It works once, within 7 days, and is not shown again.'],
  'end_date': ['تاريخ الانتهاء', 'End date'],
  'change': ['تغيير', 'Change'],
  'clear': ['مسح', 'Clear'],
  'when_sent': ['متى تصلك بيانات المريض؟', "When do you receive the patient's data?"],
  'realtime': ['فورًا', 'Immediately'],
  'daily': ['يوميًا', 'Every day'],
  'weekdays': ['أيام محددة', 'Chosen days'],
  'weekly': ['أسبوعيًا', 'Once a week'],
  'at_time': ['الساعة {a}', 'At {a}'],
  'pick_day': ['اختر يومًا', 'Choose a day'],
  'critical_switch': ['استلام القراءات الحرجة فورًا', 'Receive critical readings immediately'],
  'price_optional': ['سعر المتابعة (اختياري)', 'Follow-up price (optional)'],
  'currency': ['العملة', 'Currency'],
  'per': ['الفترة', 'Per'],
  'p_per_month': ['شهريًا', 'Month'],
  'p_per_week': ['أسبوعيًا', 'Week'],
  'p_per_care_period': ['كامل المدة', 'Whole care period'],
  'price_note': ['السعر الجديد يحتاج إلى موافقة المريض.', 'A new price needs the patient’s approval.'],
  'end_care': ['إنهاء المتابعة', 'End care'],
  'end_care_sure': ['إنهاء متابعة {a}؟ لن تصلك بيانات جديدة. لا يمكن التراجع.', 'End care for {a}? You will receive no new data. This cannot be undone.'],
  'days': ['{a} يومًا', '{a} days'],
  'waiting': ['{a} إدخالات تنتظر الإرسال التالي ({b})', '{a} entries wait for the next delivery ({b})'],
  'in_limits': ['ضمن الحدود', 'Within limits'],
  'below_limits': ['تحت الحد', 'Below'],
  'above_limits': ['فوق الحد', 'Above'],
  'of_readings': ['من {a} قراءة', 'of {a} readings'],
  'no_limits': ['حدّد حدود هذا المريض لتعمل التنبيهات.', "Set this patient's limits so that alerts work."],
  'chart_time': ['القراءات (mg/dL)', 'Readings (mg/dL)'],
  'chart_hour': ['القراءات حسب ساعة اليوم (mg/dL)', 'Readings by hour of the day (mg/dL)'],
  'lg_reading': ['قراءة', 'Reading'],
  'lg_outside': ['خارج الحدود', 'Outside the limits'],
  'lg_meal': ['وجبة', 'Meal'],
  'no_readings': ['لا توجد قراءات في هذه الفترة', 'No readings in this period'],
  'review': ['تمت المراجعة', 'Mark reviewed'],
  'reviewed': ['روجعت', 'Reviewed'],
  'unusual': ['غير معتادة لهذا المريض', 'Unusual for this patient'],
  'unusual_on': [
    '“غير معتادة”: قراءة تختلف عن سجل المريض نفسه، وليست تشخيصًا.',
    "“Unusual” means different from this patient's own history. It is not a diagnosis."
  ],
  'unusual_off': [
    'كشف القراءات غير المعتادة يبدأ بعد 30 قراءة خلال 14 يومًا على الأقل.',
    'Detection of unusual readings starts after 30 readings over at least 14 days.'
  ],
  'limits': ['الحدود', 'Limits'],
  'limits_help': [
    'بوحدة mg/dL. لا يقترح إنسولينك أي قيم: القرار لك. تُطبَّق على القراءات الجديدة.',
    'In mg/dL. Insulink suggests no values: they are your decision. They apply to new readings.'
  ],
  'l_critical_low': ['منخفض حرج: أقل من', 'Critically low: below'],
  'l_low': ['منخفض: أقل من', 'Low: below'],
  'l_high': ['مرتفع: أعلى من', 'High: above'],
  'l_critical_high': ['مرتفع حرج: أعلى من', 'Critically high: above'],
  'l_post_meal': ['بعد الأكل: أعلى من (اختياري)', 'After a meal: above (optional)'],
  'limits_order': ['يجب أن تتصاعد الحدود من المنخفض الحرج إلى المرتفع الحرج', 'Limits must rise from critically low to critically high'],
  'rules': ['تعليمات للمريض', 'Instructions'],
  'rules_help': [
    'تظهر رسالتك للمريض كما كتبتها عندما تطابق قراءته الشرط.',
    "The patient sees your message exactly as you wrote it when a reading matches."
  ],
  'no_rules': ['لا توجد تعليمات بعد', 'No instructions yet'],
  'above': ['أعلى من', 'Above'],
  'below': ['أقل من', 'Below'],
  'any_time': ['أي وقت', 'Any time'],
  'message': ['رسالتك', 'Your message'],
  'delete': ['حذف', 'Delete'],
  'report': ['تقرير القراءات غير الطبيعية', 'Report of abnormal readings'],
  'period': ['الفترة: {a} – {b}', 'Period: {a} – {b}'],
  'print': ['طباعة أو حفظ PDF', 'Print or save as PDF'],
  'summary': ['ملخص', 'Summary'],
  'summary_ai': ['كتبه الذكاء الاصطناعي من الجدول أدناه. تحقق من الجدول قبل أي قرار.', 'Written by AI from the table below. Check the table before any decision.'],
  'sum_unavailable': ['الملخص غير متاح الآن. الجدول أدناه كامل.', 'Summary not available now. The table below is complete.'],
  'sum_no_consent': ['لا يوجد ملخص: لم يوافق المريض على خدمات الذكاء الاصطناعي.', 'No summary: the patient has not agreed to AI services.'],
  'none_abnormal': ['لا توجد قراءات غير طبيعية في هذه الفترة', 'No abnormal readings in this period'],
  'report_counts': ['{a} قراءات غير طبيعية من {b}: {c} منخفضة، {d} مرتفعة', '{a} abnormal of {b} readings: {c} low, {d} high'],
  'before': ['ما سُجّل قبلها', 'Recorded before it'],
  'reasons': ['أسباب محتملة', 'Possible reasons'],
  'r_exercise': ['رياضة قبلها', 'Exercise before it'],
  'r_meal_without_rapid': ['وجبة فيها كربوهيدرات ولم يُسجل إنسولين سريع', 'Meal with carbohydrates and no rapid insulin recorded'],
  'r_illness_or_stress': ['ملاحظة عن مرض أو توتر', 'Note about illness or stress'],
  'nothing_before': ['لا شيء مسجل', 'Nothing recorded'],

  // lifestyle advice
  'advice': ['نصائح نمط الحياة', 'Lifestyle advice'],
  'advice_help': [
    'يقترح الذكاء الاصطناعي مسودات عن الطعام والرياضة والروتين اليومي من القراءات غير الطبيعية في آخر أسبوعين. '
        'لا يرى المريض شيئًا حتى تعدّل النص وتوافق عليه. لا تتضمن المسودات الإنسولين أو الأدوية أو الكميات.',
    'AI drafts advice on food, exercise and daily routine from the abnormal readings of the last 2 weeks. '
        'The patient sees nothing until you have checked the text and approved it. Drafts never cover insulin, medicines or amounts.'
  ],
  'advice_draft': ['اقتراح مسودات', 'Draft advice'],
  'advice_draft_again': ['استبدال المسودات', 'Replace the drafts'],
  'advice_waiting': ['بانتظار قرارك', 'Waiting for your decision'],
  'advice_sent': ['يراها المريض الآن', 'The patient sees now'],
  'advice_food': ['الطعام', 'Food'],
  'advice_exercise': ['الرياضة', 'Exercise'],
  'advice_routine': ['الروتين اليومي', 'Daily routine'],
  'advice_by_ai': ['مسودة من الذكاء الاصطناعي', 'AI draft'],
  'advice_text': ['ما سيقرأه المريض', 'What the patient will read'],
  'advice_because': ['القراءات التي بُنيت عليها', 'Readings behind it'],
  'advice_approve': ['موافقة وإرسال', 'Approve and send'],
  'advice_reject': ['رفض', 'Reject'],
  'advice_withdraw': ['سحب', 'Withdraw'],
  'advice_no_pattern': [
    'لا يوجد نمط متكرر يكفي لنصيحة. القراءات مع مرض أو وجبة بلا إنسولين مسجّل لا تُحتسب.',
    'No repeated pattern that supports advice. Readings with illness, or a meal without recorded insulin, are not counted.'
  ],
  'advice_no_consent': ['لم يوافق المريض على خدمات الذكاء الاصطناعي.', 'The patient has not agreed to AI services.'],
  'advice_unavailable': ['لا توجد مسودات مناسبة الآن. حاول لاحقًا.', 'No suitable drafts right now. Try again later.'],
  'my_advice': ['نصائح من طبيبك', 'Advice from your physician'],
  'my_advice_note': ['لا تغيّر الإنسولين دون سؤال طبيبك.', 'Do not change your insulin without asking your physician.'],

  // ICR and ISF
  'therapy': ['ICR وISF', 'ICR and ISF'],
  't_icr': ['نسبة الإنسولين إلى الكربوهيدرات (ICR)', 'Insulin-to-carb ratio (ICR)'],
  't_isf': ['معامل حساسية الإنسولين (ISF)', 'Insulin sensitivity factor (ISF)'],
  't_icr_unit': ['غ / وحدة', 'g / unit'],
  't_isf_unit': ['mg/dL / وحدة', 'mg/dL / unit'],
  't_icr_help': ['كم غرامًا من الكربوهيدرات تغطي وحدة واحدة من الإنسولين السريع', 'Grams of carbohydrate covered by 1 unit of rapid insulin'],
  't_isf_help': ['كم تخفض وحدة واحدة من الإنسولين السريع السكر', 'How much 1 unit of rapid insulin lowers the glucose'],
  't_current': ['القيم الحالية', 'Current values'],
  't_history': ['كل القيم المعتمدة', 'All approved values'],
  't_earlier': ['القيم السابقة', 'Earlier values'],
  't_pending': ['بانتظار موافقتك', 'Pending your approval'],
  't_pending_help': [
    'اقتراح محسوب بقواعد ثابتة، وليس بالذكاء الاصطناعي. لا يتغير شيء ولا يرى المريض شيئًا حتى توافق.',
    'Calculated with fixed rules, not by AI. Nothing changes and the patient sees nothing until you approve.'
  ],
  't_waiting': ['{a} اقتراحات ICR/ISF بانتظار موافقتك', '{a} ICR/ISF suggestions pending'],
  't_more_insulin': ['قيمة أقل تعني إنسولينًا أكثر', 'A lower value means more insulin'],
  't_less_insulin': ['قيمة أعلى تعني إنسولينًا أقل', 'A higher value means less insulin'],
  't_why_meal': [
    'من {a} وجبات طابقت جرعتها نسبة ICR الحالية: {b} انتهت بقراءة مرتفعة و{c} بقراءة منخفضة.',
    'Of {a} meals with a dose that matched the current ICR, {b} ended high and {c} ended low.'
  ],
  't_why_correction': [
    'من {a} جرعات تصحيح: {b} خفضت السكر أقل من المتوقع و{c} أكثر من المتوقع.',
    'Of {a} correction doses, {b} lowered the glucose less than expected and {c} more than expected.'
  ],
  't_cases': ['كل الحالات التي فُحصت ({a})', 'Every case checked ({a})'],
  't_r_meal_high': ['مرتفع بعد الأكل', 'High after the meal'],
  't_r_meal_low': ['منخفض بعد الأكل', 'Low after the meal'],
  't_r_meal_ok': ['ضمن الحدود', 'Within limits'],
  't_r_correction_high': ['انخفاض أقل من المتوقع', 'Fell less than expected'],
  't_r_correction_low': ['انخفاض أكثر من المتوقع', 'Fell more than expected'],
  't_r_correction_ok': ['كما هو متوقع', 'As expected'],
  't_rules_by': ['القواعد: {a}، {b}', 'Rules: {a}, {b}'],
  't_value': ['القيمة التي سيراها المريض', 'Value the patient will see'],
  't_note': ['ملاحظة عند الرفض (اختياري، لا يراها المريض)', 'Note if you reject (optional, not shown to the patient)'],
  't_sure': ['تأكيد التغيير', 'Confirm the change'],
  't_sure_help': ['سيرى المريض القيمة الجديدة فورًا مع اسمك.', 'The patient will see the new value at once, with your name.'],
  't_yes': ['نعم، غيّرها', 'Yes, change it'],
  't_ready': ['لا توجد اقتراحات بانتظارك.', 'No suggestions are waiting.'],
  't_no_change': ['القراءات لا تدعم اقتراحًا الآن.', 'The readings do not support a suggestion right now.'],
  't_rules_not_set': [
    'الاقتراحات متوقفة حتى يعتمد الأطباء الشركاء القواعد. يمكنك إدخال القيم بنفسك.',
    'Suggestions are off until the partner physicians approve the rules. You can still enter the values yourself.'
  ],
  't_values_not_set': ['أدخل القيم الأولى ليبدأ الفحص.', 'Enter the first values so that readings can be checked.'],
  't_limits_not_set': ['حدّد حدود هذا المريض أولًا.', "Set this patient's limits first."],
  'my_therapy': ['قيم ICR وISF المعتمدة', 'Your approved ICR and ISF'],
  'my_therapy_help': [
    'ICR: غرامات الكربوهيدرات التي تغطيها وحدة واحدة. ISF: كم mg/dL تخفض وحدة واحدة السكر.',
    'ICR: grams of carbohydrate that 1 unit covers. ISF: how many mg/dL 1 unit lowers the glucose.'
  ],

  // errors, by the code the server sends
  'e_price_changed': ['تغيّر السعر في هذه الأثناء. راجعه من جديد.', 'The price was changed meanwhile. Check it again.'],
  'e_values_changed': ['تغيرت القيم في هذه الأثناء. افتح الصفحة من جديد.', 'The values were changed meanwhile. Open this page again.'],
  'e_outside_range': ['القيمة خارج المدى الذي اعتمده الأطباء.', 'The value is outside the range the physicians approved.'],
  'e_already_decided': ['تم البت في هذا أو استُبدل.', 'This was already decided or replaced.'],
  'e_network': ['تعذر الاتصال بالخادم. تحقق من الإنترنت.', 'The server could not be reached. Check your connection.'],
  'e_incomplete': ['أكمل المعلومات الناقصة أو احذفها.', 'Complete the missing details or remove them.'],
  'e_no_microphone': ['لا يمكن استخدام الميكروفون. اسمح به في الإعدادات.', 'The microphone cannot be used. Allow it in the settings.'],
  'e_no_camera': ['تعذر فتح الكاميرا أو الصورة.', 'The camera or photo could not be opened.'],
  'e_no_speech': ['لم نسمع كلامًا. حاول من جديد.', 'No speech was heard. Please try again.'],
  'e_voice_unavailable': ['الصوت غير متاح الآن. اكتب القراءة من فضلك.', 'Voice is not available now. Please type the reading.'],
  'e_photo_unavailable': ['قراءة الصورة غير متاحة الآن. اكتب القراءة أو تحدّث.', 'Photo reading is not available now. Please type or speak.'],
  'e_no_value': ['تعذرت قراءة القيمة. صوّر من جديد أو اكتبها.', 'The value could not be read. Take the photo again or type it.'],
  'e_image_unreadable': ['استخدم صورة JPEG أو PNG واضحة.', 'Use a clear JPEG or PNG photo.'],
  'e_audio_unreadable': ['تعذرت قراءة التسجيل. سجّل من جديد.', 'The recording could not be read. Please record again.'],
  'e_audio_too_long': ['التسجيل أطول من 60 ثانية.', 'The recording is longer than 60 seconds.'],
  'e_file_too_large': ['الملف أكبر من 5 ميغابايت.', 'The file is larger than 5 MB.'],
  'e_ai_consent_required': ['وافق أولًا على استخدام الذكاء الاصطناعي.', 'Agree to the use of AI services first.'],
  'e_not_your_patient': ['هذا المريض ليس تحت متابعتك الآن.', 'This patient is not under your active care.'],
  'e_end_in_past': ['تاريخ الانتهاء في الماضي.', 'The end date is in the past.'],
  'e_ended': ['انتهت هذه المتابعة.', 'This care plan has ended.'],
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

  /// What to check in a draft.
  String check(String code, [String detail = '']) => this(texts.containsKey('i_$code') ? 'i_$code' : 'i_other', {'a': detail});

  /// The server's code decides the text, so errors are in the patient's language too.
  String error(String code) => this(texts.containsKey('e_$code') ? 'e_$code' : 'e_unknown');
}
