import SwiftUI

/// Privacy Policy and Terms of Use, shown in the app (text generated from /workspace/work/i20_policy.py,
/// the same text as the hosted page).
struct PolicyView: View {
    enum Kind { case privacy, terms }
    let kind: Kind
    @Environment(\.dismiss) private var dismiss

    static let effective = "28 November 2026"
    static let privacyEn: [(String, String)] = [
        ("Who we are", "i20 Sport is a sports scores app for phones. This policy explains what the app and our own server handle, and what they never do."),
        ("No account", "You never create an account or sign in. The app never asks for your name, email, phone number or location."),
        ("What stays on your phone", "Your followed teams and leagues, language, spoiler settings, alert choices, quiz scores and app icon choice are stored only on your phone, inside the app."),
        ("What our server receives", "If you turn on alerts, the app sends our own server an anonymous push token (a random code from the phone's push service that lets us deliver a notification to this app), together with what you asked to be alerted about: teams, leagues or games, event types, sounds and quiet hours. If you pin a score to the Lock Screen, a Live Activity token for that game is sent the same way. A random install identifier is used for one-per-phone features (match votes and fan ratings) and for the predict game, where you pick a nickname that only members of your private leagues see. None of this identifies you."),
        ("How long it is kept", "Game alerts are deleted automatically after full time. Other alert choices are kept until you turn them off, delete the app, or the push service tells us the token is no longer valid, at which point it is removed."),
        ("Scores and statistics", "Scores, statistics and images are fetched from public sports data services. These requests contain no personal information."),
        ("No ads, no tracking", "i20 Sport shows no ads, uses no analytics or tracking SDKs, does not track you across apps or websites, and never sells or shares data with advertisers or data brokers."),
        ("Children", "The app is suitable for all ages and does not knowingly collect personal information from anyone."),
        ("Your choices", "Turn alerts off in Settings → Notifications, or remove a single subscription by swiping it. Deleting the app removes everything stored on your phone; tokens on our server stop working and are deleted."),
        ("Changes", "If this policy changes, the new version will appear in the app with a new effective date."),
        ("Contact", "Questions about privacy: m0290477@gmail.com")
    ]
    static let privacyAr: [(String, String)] = [
        ("من نحن", "i20 سبورت تطبيق نتائج رياضية للآيفون. توضّح هذه السياسة ما يتعامل معه التطبيق وخادمنا، وما لا يفعلانه أبداً."),
        ("بدون حساب", "لا تنشئ حساباً ولا تسجّل الدخول. لا يطلب التطبيق اسمك أو بريدك أو رقمك أو موقعك."),
        ("ما يبقى على جهازك", "الفرق والدوريات التي تتابعها واللغة وإعدادات إخفاء النتائج واختيارات التنبيهات ونتائج المسابقة والأيقونة تُحفظ على جهازك فقط."),
        ("ما يستلمه خادمنا", "عند تفعيل التنبيهات يرسل التطبيق إلى خادمنا رمز إشعارات مجهولاً (رمز عشوائي من خدمة الإشعارات في الهاتف) مع ما طلبت التنبيه عنه: فرق أو دوريات أو مباريات، وأنواع الأحداث، والأصوات، وساعات الهدوء. عند تثبيت النتيجة على شاشة القفل يُرسل رمز النشاط المباشر لتلك المباراة. يُستخدم معرّف تثبيت عشوائي لميزات المرة الواحدة لكل هاتف (التصويت وتقييم الجماهير) ولعبة التوقعات، حيث تختار لقباً لا يراه إلا أعضاء دورياتك الخاصة. لا شيء من ذلك يعرّف بك."),
        ("مدة الاحتفاظ", "تُحذف تنبيهات المباراة تلقائياً بعد نهايتها. تبقى بقية الاختيارات حتى تطفئها أو تحذف التطبيق أو تبلغنا خدمة الإشعارات أن الرمز لم يعد صالحاً فيُحذف."),
        ("النتائج والإحصاءات", "تُجلب النتائج والإحصاءات والصور من خدمات بيانات رياضية عامة، ولا تحمل الطلبات أي بيانات شخصية."),
        ("بلا إعلانات ولا تتبّع", "لا إعلانات، ولا أدوات تحليل أو تتبّع، ولا تتبّع عبر التطبيقات أو المواقع، ولا نبيع أو نشارك أي بيانات مع المعلنين أو وسطاء البيانات."),
        ("الأطفال", "التطبيق مناسب لكل الأعمار ولا يجمع عن قصد معلومات شخصية من أي أحد."),
        ("خياراتك", "أطفئ التنبيهات من الإعدادات ← الإشعارات، أو احذف اشتراكاً واحداً بالسحب. حذف التطبيق يزيل كل ما على جهازك، وتتوقف الرموز على خادمنا وتُحذف."),
        ("التغييرات", "إذا تغيّرت السياسة ستظهر النسخة الجديدة في التطبيق بتاريخ سريان جديد."),
        ("التواصل", "لأسئلة الخصوصية: m0290477@gmail.com")
    ]
    static let termsEn: [(String, String)] = [
        ("Using i20 Sport", "i20 Sport is free to use for personal, non-commercial purposes. By using the app you agree to these terms."),
        ("Information only", "Scores, statistics, odds and other figures are shown for information and entertainment. They can be delayed or inaccurate. Do not rely on them for betting or any financial decision."),
        ("No betting or money", "The app has no betting, no payments and no prizes. Quiz and prediction games are for fun only."),
        ("Fair use", "Do not misuse the app or our server, for example by automated scraping, overloading it, or interfering with other users."),
        ("Content and trademarks", "Team names, crests and competition names belong to their owners and are used only to identify teams and competitions. Legend photos are used under their free licences, credited in Credits & Licenses. Trophy illustrations are our own generic designs."),
        ("No warranty", "The app is provided as is, without warranties of any kind. To the extent allowed by law we are not liable for losses arising from its use."),
        ("Changes", "We may update the app and these terms. The current version is always available in the app."),
        ("Contact", "m0290477@gmail.com")
    ]
    static let termsAr: [(String, String)] = [
        ("استخدام i20 سبورت", "التطبيق مجاني للاستخدام الشخصي غير التجاري. باستخدامه توافق على هذه الشروط."),
        ("للمعلومة فقط", "النتائج والإحصاءات والأسعار للمعلومة والترفيه وقد تتأخر أو تكون غير دقيقة. لا تعتمد عليها للمراهنة أو أي قرار مالي."),
        ("بلا مراهنة ولا أموال", "لا مراهنات ولا مدفوعات ولا جوائز. المسابقات والتوقعات للمتعة فقط."),
        ("الاستخدام العادل", "لا تسئ استخدام التطبيق أو خادمنا، مثل السحب الآلي للبيانات أو إثقاله أو التأثير على المستخدمين الآخرين."),
        ("المحتوى والعلامات", "أسماء الفرق وشعاراتها وأسماء البطولات ملك لأصحابها وتُستخدم للتعريف فقط. صور الأساطير مستخدمة وفق تراخيصها الحرة ومذكورة في الحقوق والتراخيص. رسوم الكؤوس تصاميم عامة خاصة بنا."),
        ("بلا ضمان", "يُقدَّم التطبيق كما هو دون أي ضمانات. وفي حدود القانون لسنا مسؤولين عن أي خسارة ناتجة عن استخدامه."),
        ("التغييرات", "قد نحدّث التطبيق وهذه الشروط، والنسخة الحالية متاحة دائماً في التطبيق."),
        ("التواصل", "m0290477@gmail.com")
    ]

    private var items: [(String, String)] {
        switch kind { case .privacy: L.isArabic ? Self.privacyAr : Self.privacyEn; case .terms: L.isArabic ? Self.termsAr : Self.termsEn }
    }
    private var title: String { kind == .privacy ? L.s("Privacy Policy") : L.s("Terms of Use") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: kind == .privacy ? "hand.raised.fill" : "doc.text.fill").font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.brand)
                        .frame(width: 56, height: 56).background(Circle().fill(Theme.brand.opacity(0.15)))
                    Text(title).font(.rounded(30, .black))
                    Text(L.f("Effective %@", Self.effective)).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary)
                    if kind == .privacy {
                        HStack(spacing: 6) {
                            ForEach([L.s("No account"), L.s("No ads"), L.s("No tracking"), L.s("Never sold")], id: \.self) { t in
                                Text(t).font(.rounded(12, .bold)).foregroundStyle(Theme.brand).padding(.horizontal, 9).padding(.vertical, 5)
                                    .overlay(Capsule().strokeBorder(Theme.brand.opacity(0.7)))
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .padding(.bottom, 6)
                ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)").font(.rounded(13, .black)).foregroundStyle(.black).frame(width: 24, height: 24).background(Circle().fill(Theme.brand))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(it.0).font(.rounded(17, .heavy))
                            Text(it.1).font(.rounded(15, .regular)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 0)
                    }
                    .card(padding: 16)
                }
            }
            .padding(16)
        }
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: "", leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }))
                .background(Theme.base)
        }
        .fontDesign(.rounded)
    }
}
