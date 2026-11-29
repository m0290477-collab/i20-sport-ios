import Foundation

extension L {
    /// Build 9: menu-only navigation, search, launch gate, intro coach, results-only leagues, toasts.
    static let ar9: [String: String] = [
        "Menu": "القائمة", "Quiz": "الاختبار", "More": "المزيد",
        "1 game later": "مباراة واحدة لاحقاً", "%d games later": "%d مباريات لاحقاً",
        "Profile not available yet": "الملف الشخصي غير متاح بعد", "Open profile": "افتح الملف الشخصي",
        "Players": "اللاعبون", "Updated just now": "تم التحديث الآن", "vs %@": "ضد %@",
        "Results only": "النتائج فقط", "Results only · final scores, no live updates": "النتائج فقط · النتائج النهائية بلا تحديث مباشر",
        "How it works": "كيف يعمل", "Closes the tips": "يغلق النصائح", "Show tips again": "أظهر النصائح مجدداً",
        "Tips will show again": "ستظهر النصائح مجدداً", "Add a widget": "أضف ودجت",
        // Legends
        "1 · Browse the greatest of all time": "١ · تصفّح أعظم الأساطير", "Legends from every sport, with their real numbers.": "أساطير من كل رياضة بأرقامهم الحقيقية.",
        "2 · Open a legend: career, trophies, records": "٢ · افتح أسطورة: المسيرة والألقاب والأرقام", "Every club, every title and the records they still hold.": "كل نادٍ وكل لقب والأرقام التي ما زالوا يحملونها.",
        "3 · Test yourself in the Quiz": "٣ · اختبر نفسك في الاختبار", "Four modes, a timer and a streak to beat.": "أربعة أنماط ومؤقت وسلسلة لتتغلب عليها.",
        // Moments
        "1 · Every big moment as a card": "١ · كل لحظة كبيرة في بطاقة", "Goals, red cards and big plays from today's games.": "الأهداف والبطاقات الحمراء واللقطات الكبيرة من مباريات اليوم.",
        "2 · React with one tap": "٢ · تفاعل بلمسة واحدة", "Pick a reaction and see how hot each moment is.": "اختر تفاعلاً وشاهد مدى سخونة كل لحظة.",
        "3 · Vote the moment of the match": "٣ · صوّت للحظة المباراة", "At full time, pick the best moment and share it.": "عند نهاية المباراة اختر أفضل لحظة وشاركها.",
        // Play / Predict / Quiz
        "1 · Predict scores with friends": "١ · توقّع النتائج مع أصدقائك", "2 · More games": "٢ · ألعاب أخرى",
        "Legends Quiz, My XI and the Transfer Center are here too.": "اختبار الأساطير وتشكيلتي ومركز الانتقالات هنا أيضاً.",
        "1 · Pick a score before kick-off": "١ · اختر النتيجة قبل البداية", "Predictions lock when the game starts.": "تُقفل التوقعات عند بداية المباراة.",
        "2 · Play in a private league": "٢ · العب في دوري خاص", "Create a league, share the code, climb the table.": "أنشئ دورياً وشارك الرمز وتصدّر الترتيب.",
        "1 · Choose a mode": "١ · اختر نمطاً", "Who am I, Higher or lower, True or false, Career path.": "من أنا، أعلى أو أقل، صح أو خطأ، المسيرة.",
        "2 · Beat the clock": "٢ · تغلّب على الوقت", "Fast answers score more. Keep your streak alive.": "الإجابة الأسرع تكسب نقاطاً أكثر. حافظ على سلسلتك.",
        // Builder / Transfers
        "1 · Pick a formation": "١ · اختر الخطة", "Tap a shape, then tap any spot on the pitch.": "اختر شكلاً ثم المس أي مركز في الملعب.",
        "2 · Choose any player": "٢ · اختر أي لاعب", "Search by name or pick from a team's squad, with photos.": "ابحث بالاسم أو اختر من تشكيلة فريق، مع الصور.",
        "3 · Share your XI": "٣ · شارك تشكيلتك", "Save it as a picture and send it to friends.": "احفظها كصورة وأرسلها لأصدقائك.",
        "1 · Done deals only": "١ · صفقات منجزة فقط", "2 · Filter by league": "٢ · صفِّ حسب الدوري",
        "See who joined and who left your league's clubs.": "شاهد من انضم ومن غادر أندية دوريك.",
        // Customize / pin / Match Day / widgets / notifications
        "1 · Star a league to follow it": "١ · ضع نجمة على الدوري لمتابعته", "Followed leagues make up your Home.": "الدوريات المتابَعة تكوّن صفحتك الرئيسية.",
        "2 · Drag to reorder": "٢ · اسحب لإعادة الترتيب", "Hold the handle and move a league up or down.": "امسك المقبض وحرّك الدوري للأعلى أو للأسفل.",
        "1 · Pin the score": "١ · ثبّت النتيجة", "Keep this game's live score on your Lock Screen.": "أبقِ نتيجة هذه المباراة المباشرة على شاشة القفل.",
        "2 · It updates by itself": "٢ · تتحدّث تلقائياً", "Goals and the final score arrive while your phone is locked.": "تصلك الأهداف والنتيجة النهائية وهاتفك مقفل.",
        "1 · Match Day": "١ · يوم المباراة", "About an hour before your team plays, the score pins itself.": "قبل مباراة فريقك بساعة تقريباً تُثبَّت النتيجة تلقائياً.",
        "2 · Nothing to remember": "٢ · لا شيء لتتذكره", "Turn it off any time in Settings.": "أوقفه متى شئت من الإعدادات.",
        "1 · Add a widget": "١ · أضف ودجت", "Touch and hold your Home Screen, tap +, then find i20 Sport.": "المس الشاشة الرئيسية مطولاً، اضغط + ثم ابحث عن i20 Sport.",
        "2 · Pick a size": "٢ · اختر الحجم", "My Team, Today's games or a league table.": "فريقي، مباريات اليوم أو جدول الدوري.",
        "1 · Choose what alerts you": "١ · اختر ما ينبّهك", "Goals, red cards, kick-off, full time: each one on or off.": "الأهداف والبطاقات الحمراء والبداية والنهاية: كلٌّ منها تشغيل أو إيقاف.",
        "2 · Each alert has its own sound": "٢ · لكل تنبيه صوته الخاص", "Tap ▶︎ to hear it. Quiet by design.": "اضغط ▶︎ لتسمعه. هادئ عن قصد.",
        // Replay / compare / favourites
        "1 · Goals, drawn for you": "١ · الأهداف مرسومة لك", "Each goal as a 2D replay from the shot data.": "كل هدف كإعادة ثنائية الأبعاد من بيانات التسديدات.",
        "2 · Tap to replay": "٢ · المس للإعادة", "Pick a goal to watch it again.": "اختر هدفاً لتشاهده مجدداً.",
        "1 · Team comparison": "١ · مقارنة الفريقين", "Form, goals and key numbers side by side.": "المستوى والأهداف والأرقام المهمة جنباً إلى جنب.",
        "2 · Last ten games": "٢ · آخر عشر مباريات", "Wins, draws and losses at a glance.": "الانتصارات والتعادلات والهزائم بلمحة.",
        "1 · Follow teams and players": "١ · تابع الفرق واللاعبين", "They get a ★ on Home and their own alerts.": "تحصل على ★ في الرئيسية وتنبيهات خاصة بها.",
        "2 · Change them any time": "٢ · غيّرها متى شئت", "Settings → My favourites.": "الإعدادات ← مفضلاتي.",
    ]
}
