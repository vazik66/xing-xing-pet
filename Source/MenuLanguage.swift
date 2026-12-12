import Foundation

enum MenuLanguage: Int, CaseIterable {
    case automatic, english, russian

    var useRussian: Bool {
        self == .russian || (self == .automatic && Locale.preferredLanguages.first?.hasPrefix("ru") == true)
    }
    var name: String {
        switch self {
        case .automatic: return "Match macOS"
        case .english: return "English"
        case .russian: return "Русский"
        }
    }
    func text(_ key: String) -> String {
        useRussian ? Self.ru[key] ?? key : key
    }
    static let tips = [
        "Wave the pointer back and forth near her.",
        "Click her raised palm for a high five.",
        "Hold still, then rub her belly to tickle her.",
        "Drag right away to move her.",
        "Double-click for another treat.",
        "Grab the ball and flick it to throw."
    ]
    private static let ru = [
        "Ask about the screen":"Спросить про экран",
        "Chat with Xing Xing":"Чат с Син Син", "Talk to Xing Xing":"Поговорить с Син Син",
        "Listen for Xing Xing":"Слушать «Син Син»", "Stop":"Остановить", "Finish speaking":"Завершить фразу",
        "Xing Xing":"Син Син", "Match macOS":"Как в macOS",
        "Taking a walk":"Гуляет", "Take a walk":"Погулять", "Sit down":"Сесть",
        "Bare teeth":"Показать зубы", "Baring her teeth":"Скалится",
        "Wave hello":"Помахать лапкой", "Stretch legs":"Размять лапки",
        "Give a treat":"Угостить", "Mandarin":"Мандарин", "Banana slice":"Кусочек банана",
        "Strawberry":"Клубника", "Play catch":"Поиграть в мяч", "Put ball away":"Убрать мяч",
        "Play with a butterfly":"Поиграть с бабочкой", "End play":"Отпустить бабочку",
        "Stretch and yawn":"Потянуться и зевнуть", "Take a nap":"Вздремнуть", "Wake up":"Разбудить",
        "Look":"Образ", "Blossom":"Цветок", "Straw hat":"Соломенная шляпка",
        "None":"Без украшений", "Red bow":"Красный бант", "Golden crown":"Золотая корона",
        "Orange in lap":"Апельсин на коленях", "In her hand":"В лапке", "Empty":"Ничего",
        "Red apple":"Красное яблоко", "Pink daisy":"Розовая ромашка", "Bamboo sprig":"Веточка бамбука",
        "Teddy bear":"Плюшевый мишка", "Personality":"Характер", "Mellow":"Спокойная",
        "Curious":"Любопытная", "Playful":"Игривая", "Size":"Размер",
        "Tiny":"Крошечная", "Small":"Маленькая", "Medium":"Средняя", "Large":"Большая",
        "Behavior":"Поведение", "Wander occasionally":"Иногда гулять самой",
        "Follow pointer":"Следить за курсором", "Nap after 20 minutes":"Засыпать через 20 минут",
        "Reduce motion":"Меньше движений", "Copy portrait":"Скопировать портрет",
        "Quit Xing Xing":"Закрыть Син Син", "Gestures":"Как играть",
        "Cuddling her bear":"Спит в обнимку с мишкой", "Napping":"Дремлет",
        "High five!":"Дай пять!", "Ticklish!":"Щекотно!", "Enjoying scratches":"Нежится",
        "Playing catch":"Играет в мяч", "Watching a butterfly":"Следит за бабочкой",
        "Enjoying a snack":"Лакомится", "Feeling loved":"Рада ласке",
        "Ready for a snack":"Хочет перекусить", "Feeling content":"Довольна",
        "Grooming":"Чешет щёчку", "Taking a closer look":"Разглядывает находку",
        "Happy belly":"Гладит животик", "Listening":"Прислушивается", "Nodding along":"Кивает",
        "Reaching out":"Тянется лапкой", "Stretching her feet":"Разминает лапки", "Saying hello":"Здоровается",
        tips[0]:"Помаши курсором рядом с Син Син.",
        tips[1]:"Нажми на поднятую ладошку, чтобы дать пять.",
        tips[2]:"Зажми кнопку, подожди и пощекочи животик.",
        tips[3]:"Чтобы передвинуть Син Син, тяни сразу.",
        tips[4]:"Двойной клик повторяет последнее угощение.",
        tips[5]:"Схвати мяч, размахнись и отпусти."
    ]
}
