import Foundation
import OrganizerCore

enum AppLanguage: String, CaseIterable, Identifiable {
    case en, ru
    var id: String { rawValue }
    var title: String { self == .en ? "English" : "Русский" }
}

/// In-app localization (English by default, switchable in Settings).
func L(_ key: String, _ args: CVarArg...) -> String {
    let lang = AppLanguage(rawValue: UserDefaults.standard.string(forKey: SettingsKey.language) ?? "en") ?? .en
    let pair = Strings.table[key]
    let s = (lang == .ru ? pair?.1 : pair?.0) ?? key
    return args.isEmpty ? s : String(format: s, arguments: args)
}

extension OperationKind {
    var title: String { L("op.\(rawValue).title") }
    var details: String { L("op.\(rawValue).details") }
    var icon: String {
        switch self {
        case .names: return "text.badge.plus"
        case .artists: return "person.2.badge.gearshape"
        case .genres: return "guitars"
        case .duplicates: return "square.on.square.badge.person.crop"
        case .covers: return "photo.on.rectangle"
        case .folders: return "folder.badge.person.crop"
        }
    }
}

extension StepKind { var title: String { L("step.\(rawValue)") } }
extension StatKey { var title: String { L("stat.\(rawValue)") } }
extension LogKind { var title: String { L("log.\(rawValue)") } }

enum Strings {
    static let table: [String: (String, String)] = [
        "app.name": ("Music Organizer", "Music Organizer"),

        // Welcome
        "welcome.title": ("Choose your music folder", "Выберите папку с музыкой"),
        "welcome.text": ("All operations run over the audio files in this folder and its subfolders.",
                         "Все операции выполняются над аудиофайлами в этой папке и её подпапках."),
        "welcome.choose": ("Choose Folder…", "Выбрать папку…"),

        // Main
        "main.library": ("Library", "Библиотека"),
        "main.change": ("Change…", "Изменить…"),
        "main.files": ("%d audio files", "Аудиофайлов: %d"),
        "main.scanning": ("Scanning…", "Сканирование…"),
        "main.operations": ("Operations", "Операции"),
        "main.order": ("Selected operations run top to bottom.", "Выбранные операции выполняются сверху вниз."),
        "main.dryRun": ("Dry run — show what would change, write nothing", "Пробный запуск — показать изменения, ничего не записывать"),
        "main.start": ("Start", "Начать"),
        "main.cancel": ("Cancel", "Отменить"),
        "main.noneSelected": ("Select at least one operation", "Выберите хотя бы одну операцию"),
        "main.editGenres": ("Edit Genres…", "Редактировать жанры…"),
        "main.genreOverride": ("Replace genres in the checked folders with the online genre (if not found, the current tag is mapped)",
                               "Переопределять жанры в отмеченных папках жанром из интернета (если не найден — текущий тег приводится к разрешённым)"),
        "main.online": ("Look up unknown genres online (MusicBrainz, Deezer)", "Искать неизвестные жанры онлайн (MusicBrainz, Deezer)"),
        "main.translit": ("Treat transliterations as one artist (Кино = Kino)", "Считать транслитерацию одним исполнителем (Кино = Kino)"),
        "main.fuzzy": ("Also suggest near matches (typos) — off by default in review", "Также предлагать похожие написания (опечатки) — в проверке выключены"),
        "main.updateAvailable": ("Version %@ is available", "Доступна версия %@"),
        "main.install": ("Install", "Установить"),

        "op.names.title": ("Artist & title from file names", "Исполнитель и название из имени файла"),
        "op.names.details": ("Fills an empty artist tag (and empty title) from \"Artist - Title.ext\". Existing tags are kept; \"Various\"/\"Unknown Artist\" count as empty.",
                             "Заполняет пустой тег исполнителя (и пустое название) из «Исполнитель - Название.ext». Существующие теги не трогает; «Various»/«Unknown Artist» считаются пустыми."),
        "op.artists.title": ("One spelling per artist", "Единое написание исполнителей"),
        "op.artists.details": ("Finds artists written differently (10AGE / 10age / 10 age) and rewrites them to one name. You review the groups before anything is written.",
                               "Находит исполнителей, записанных по-разному (10AGE / 10age / 10 age), и приводит к одному имени. Перед записью группы показываются на проверку."),
        "op.genres.title": ("Genres to the allowed list", "Жанры к разрешённому списку"),
        "op.genres.details": ("Maps genre tags to the allowed genres; otherwise uses the artist's other tracks, then online lookup. If nothing is found, you pick the genre by ear at the end.",
                              "Приводит теги жанров к разрешённым; иначе берёт жанр других треков исполнителя, затем ищет онлайн. Если ничего не нашлось, в конце жанр можно выбрать на слух."),

        "op.duplicates.title": ("Remove duplicate songs", "Удаление дублей песен"),
        "op.duplicates.details": ("Finds copies of the same song (same artists and title, similar length) in the checked folders. The best copy is kept (lossless, then higher bitrate, then larger file); the others are moved to the Trash.",
                                  "Находит копии одной песни (те же исполнители и название, близкая длительность) в отмеченных папках. Остаётся лучшая копия (lossless, затем выше битрейт, затем больше файл), остальные переносятся в Корзину."),
        "main.duplicates.none": ("No folders selected for duplicates", "Не выбраны папки для поиска дублей"),

        "op.covers.title": ("Download covers", "Загрузка обложек"),
        "op.covers.details": ("Finds the cover of each song without one by artist and title (Deezer, then iTunes) and embeds it into the file. Existing covers are kept.",
                              "Для песен без обложки ищет её по исполнителю и названию (Deezer, затем iTunes) и встраивает в файл. Существующие обложки не трогает."),

        "op.folders.title": ("Folders for top artists", "Папки для топ-исполнителей"),
        "op.folders.details": ("Counts tracks per artist (feat. included) in the checked folders. An artist with enough tracks gets a folder in \"artists/\" and their tracks are moved there; featured artists are added to the folder name, comma-separated.",
                               "Считает треки каждого исполнителя (вместе с фитами) в отмеченных папках. Для исполнителя с нужным числом треков создаётся папка в «artists/», и его треки переносятся туда; исполнители из фитов дописываются в название папки через запятую."),
        "main.folders.min": ("Minimum tracks per artist: %d", "Минимум треков у исполнителя: %d"),
        "main.folders.sources": ("Folders to process:", "Обрабатываемые папки:"),
        "main.folders.root": ("Files in the root folder", "Файлы в корне папки"),
        "main.folders.none": ("No folders selected", "Папки не выбраны"),

        // Progress
        "run.overall": ("Overall", "Всего"),
        "run.elapsed": ("Elapsed %@", "Прошло %@"),
        "run.eta": ("about %@ left", "осталось ~%@"),
        "run.waiting": ("Waiting", "Ожидание"),
        "run.done": ("Done", "Готово"),
        "run.cancelled": ("Cancelled", "Отменено"),
        "run.finished": ("Finished", "Завершено"),
        "run.finishedDry": ("Dry run finished — nothing was written", "Пробный запуск завершён — ничего не записано"),
        "run.saveReport": ("Save Report…", "Сохранить отчёт…"),
        "run.back": ("Back", "Назад"),
        "run.log": ("Log", "Журнал"),
        "run.all": ("All", "Все"),
        "run.emptyLog": ("No entries yet", "Записей пока нет"),
        "run.shown": ("Showing last %d of %d", "Показаны последние %d из %d"),
        "run.reveal": ("Show in Finder", "Показать в Finder"),

        "step.readingTags": ("Reading tags", "Чтение тегов"),
        "step.lookingUp": ("Mapping and online lookup", "Сопоставление и онлайн-поиск"),
        "step.writing": ("Writing tags", "Запись тегов"),
        "step.waitingReview": ("Waiting for your review", "Ожидает вашей проверки"),
        "step.moving": ("Moving files", "Перенос файлов"),
        "step.trashing": ("Moving duplicates to the Trash", "Перенос дублей в Корзину"),
        "step.embeddingCovers": ("Looking up and embedding covers", "Поиск и встраивание обложек"),

        "stat.unchanged": ("unchanged", "без изменений"),
        "stat.mapped": ("mapped", "сопоставлено"),
        "stat.library": ("from library", "из библиотеки"),
        "stat.online": ("online", "онлайн"),
        "stat.notFound": ("not found", "не найдено"),
        "stat.filled": ("filled", "заполнено"),
        "stat.noArtistInName": ("no artist in name", "нет исполнителя в имени"),
        "stat.noTagSupport": ("no tag support", "формат без тегов"),
        "stat.groups": ("groups found", "найдено групп"),
        "stat.rewritten": ("files rewritten", "файлов изменено"),
        "stat.moved": ("moved", "перенесено"),
        "stat.foldersCreated": ("folders created", "создано папок"),
        "stat.foldersRenamed": ("folders renamed", "переименовано папок"),
        "stat.moveError": ("move errors", "ошибок переноса"),
        "stat.trashed": ("moved to Trash", "в Корзину"),
        "stat.trashError": ("trash errors", "ошибок удаления"),
        "stat.coverAdded": ("covers added", "добавлено обложек"),
        "stat.artistPhoto": ("artist photos added", "добавлено фото исполнителя"),
        "stat.manual": ("picked by you", "выбрано вами"),
        "stat.downloadError": ("download errors", "ошибок загрузки"),
        "stat.readError": ("read errors", "ошибок чтения"),
        "stat.writeError": ("write errors", "ошибок записи"),

        "log.changed": ("Changed", "Изменено"),
        "log.skipped": ("Skipped", "Пропущено"),
        "log.error": ("Errors", "Ошибки"),

        // Artist review
        "review.title": ("Review artist spellings", "Проверьте написание исполнителей"),
        "review.text": ("Checked groups will be rewritten to the name in the field. Edit it if needed.",
                        "Отмеченные группы будут приведены к имени в поле. При необходимости отредактируйте его."),
        "review.apply": ("Apply %d Groups", "Применить групп: %d"),
        "review.skip": ("Skip", "Пропустить"),
        "review.fuzzy": ("near match", "похожее"),
        "review.search": ("Search", "Поиск"),
        "review.all": ("Select All", "Выбрать все"),
        "review.none": ("Select None", "Снять все"),
        "review.uses": ("%d uses", "использований: %d"),

        // Genre review
        "genreReview.title": ("Pick genres by ear", "Выберите жанр на слух"),
        "genreReview.text": ("No genre was found for these songs. Play a song and pick its genre; songs left at \"—\" stay without one.",
                             "Для этих песен жанр не нашёлся. Включите песню и выберите жанр; песни с «—» останутся без жанра."),
        "genreReview.apply": ("Write %d Genres", "Записать жанров: %d"),
        "genreReview.skip": ("Skip", "Пропустить"),
        "genreReview.none": ("—", "—"),
        "genreReview.play": ("Play from a third of the song", "Слушать с трети песни"),
        "genreReview.open": ("Open in the default player", "Открыть в плеере по умолчанию"),
        "genreReview.unsupported": ("Cannot play this format here: open it in a player", "Этот формат здесь не играет — откройте в плеере"),

        // Genres editor
        "genres.window": ("Genres", "Жанры"),
        "genres.tab.genres": ("Genres & Synonyms", "Жанры и синонимы"),
        "genres.tab.keywords": ("Keywords", "Ключевые слова"),
        "genres.tab.ignored": ("Ignored Online Tags", "Игнорируемые онлайн-теги"),
        "genres.name": ("Genre written to tags", "Жанр, который пишется в тег"),
        "genres.synonyms": ("Synonyms — one per line, case-insensitive", "Синонимы — по одному на строку, регистр не важен"),
        "genres.new": ("New Genre", "Новый жанр"),
        "genres.select": ("Select a genre", "Выберите жанр"),
        "genres.conflicts": ("Listed under several genres (the last one wins): %@", "Указаны у нескольких жанров (побеждает последний): %@"),
        "genres.keywords.help": ("If a value is not a known synonym, the first rule whose keyword it contains decides the genre.",
                                 "Если значение не найдено среди синонимов, жанр определяет первое правило, ключевое слово которого в нём содержится."),
        "genres.keyword": ("Keyword", "Ключевое слово"),
        "genres.genre": ("Genre", "Жанр"),
        "genres.ignored.help": ("Online tags that are not genres (countries, decades…), one per line.",
                                "Онлайн-теги, которые не являются жанрами (страны, десятилетия…), по одному на строку."),
        "genres.import": ("Import genres.txt…", "Импорт genres.txt…"),
        "genres.export": ("Export genres.txt…", "Экспорт genres.txt…"),
        "genres.reset": ("Reset to Defaults", "Сбросить по умолчанию"),
        "genres.resetConfirm": ("Replace all genres, keywords and ignored tags with the defaults?", "Заменить все жанры, ключевые слова и игнорируемые теги значениями по умолчанию?"),
        "genres.clearCache": ("Clear Online Cache", "Очистить онлайн-кэш"),
        "genres.count": ("%d genres", "Жанров: %d"),

        // Settings
        "settings.general": ("General", "Основные"),
        "settings.updates": ("Updates", "Обновления"),
        "settings.language": ("Language", "Язык"),
        "settings.folder": ("Music folder", "Папка с музыкой"),
        "settings.notSet": ("Not selected", "Не выбрана"),
        "settings.version": ("Version %@ (build %@)", "Версия %@ (сборка %@)"),
        "settings.autoCheck": ("Check for updates automatically", "Автоматически проверять обновления"),
        "settings.checkNow": ("Check Now", "Проверить сейчас"),
        "settings.lastCheck": ("Last checked: %@", "Последняя проверка: %@"),
        "settings.never": ("never", "никогда"),

        // Updater
        "update.checking": ("Checking…", "Проверка…"),
        "update.upToDate": ("You have the latest version.", "У вас последняя версия."),
        "update.available": ("Version %@ is available.", "Доступна версия %@."),
        "update.install": ("Download and Install", "Скачать и установить"),
        "update.downloading": ("Downloading…", "Загрузка…"),
        "update.installing": ("Installing, the app will restart…", "Установка, приложение перезапустится…"),
        "update.error": ("Update failed: %@", "Ошибка обновления: %@"),
        "update.devBuild": ("Updates are installed only into a built .app bundle.", "Обновления устанавливаются только в собранный .app."),
        "update.notes": ("What's new", "Что нового"),
    ]
}
