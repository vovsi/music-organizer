import Testing
@testable import OrganizerCore

@Suite struct NameParserTests {
    @Test func parsesExamplesFromReadme() {
        func p(_ s: String) -> [String]? { NameParser.parse(fileName: s).map { [$0.artist, $0.title] } }
        #expect(p("Гражданская Оборона - Поле одуванчиков.m4a") == ["Гражданская Оборона", "Поле одуванчиков"])
        #expect(p("23꞉45 feat. 5ivesta - Я буду.mp3") == ["23:45 feat. 5ivesta", "Я буду"])
        #expect(p("07 - Artist - Title.mp3") == ["Artist", "Title"])
        #expect(p("07. Artist - Title.mp3") == ["Artist", "Title"])
        #expect(p("Хиты 2006 - 027 Artist - Title.mp3") == ["Artist", "Title"])
        #expect(p("Хиты 2007 | Artist - Title.mp3") == ["Artist", "Title"])
        #expect(p("Artist - Title (zaycev.net).mp3") == ["Artist", "Title"])
        #expect(p("Artist - Title [#Папка2000х].mp3") == ["Artist", "Title"])
        #expect(p("Канги — Привет, родня.mp3") == ["Канги", "Привет, родня"])
        #expect(p("Artist - Artist - Song.mp3") == ["Artist", "Song"])
        #expect(p("02 - BE THERE.flac") == nil)
        #expect(p("No Tomorrow.m4a") == nil)
        #expect(p("9convert.com - LVTE BLOOMER MUD_320kbps.mp3") == nil)
    }

    @Test func placeholders() {
        #expect(NameParser.isEmptyArtist("Various Artists"))
        #expect(NameParser.isEmptyArtist("  "))
        #expect(!NameParser.isEmptyArtist("10AGE"))
    }

    @Test func candidates() {
        #expect(NameParser.artistCandidates(fileName: "x.mp3", artist: "Far East Movement ft. The Cataracs")
                == ["Far East Movement ft. The Cataracs", "Far East Movement", "The Cataracs"])
        #expect(NameParser.artistCandidates(fileName: "01 - Kino - Gruppa krovi.mp3", artist: nil) == ["Kino"])
        #expect(NameParser.artistCandidates(fileName: "x.mp3", artist: "4 Позиции Бруно х akiaura")
                == ["4 Позиции Бруно х akiaura", "4 Позиции Бруно", "akiaura"])
    }
}

@Suite struct GenreMapperTests {
    let m = GenreMapper(.default)

    @Test func mapping() {
        #expect(m.mapValues(["Rap/Hip Hop"]) == "Hip-Hop")
        #expect(m.mapValues(["русский рэп"]) == "Hip-Hop")
        #expect(m.mapValues(["Electronic; Dance"]) == "Electronic")
        #expect(m.mapValues(["melodic dubstep"]) == "Electronic")
        #expect(m.mapValues(["  DEEP   house "]) == "House")
        #expect(m.mapValues(["something weird"]) == nil)
        #expect(m.mapValues(["russian", "rock"], skipIgnored: true) == "Rock")
    }

    @Test func genresTextRoundTrip() {
        let cfg = GenreConfig.default
        #expect(cfg.genres.count == 28)
        #expect(GenreConfig.parseGenresText(cfg.genresText()).map(\.name) == cfg.genreNames)
    }
}

@Suite struct ArtistNormalizerTests {
    @Test func groupsSpellings() {
        let occ = ["10AGE": 5, "10age": 2, "10 age": 1, "Kizaru": 3, "Oxxxymiron": 4, "Oxxymiron": 1]
        let groups = ArtistNormalizer.groups(occurrences: occ, options: .init())
        #expect(groups.count == 1)
        #expect(groups[0].canonical == "10AGE")
        #expect(groups[0].included)

        let fuzzy = ArtistNormalizer.groups(occurrences: occ, options: .init(fuzzy: true))
        let ox = fuzzy.first { $0.canonical == "Oxxxymiron" }
        #expect(ox?.isFuzzy == true && ox?.included == false)
    }

    @Test func translit() {
        let g = ArtistNormalizer.groups(occurrences: ["Кино": 3, "Kino": 1], options: .init(transliterate: true))
        #expect(g.first?.canonical == "Кино")
    }

    @Test func rewriteKeepsFeat() {
        let map = ["10age": "10AGE", "10 age": "10AGE"]
        #expect(ArtistNormalizer.rewrite("10age feat. Kizaru", mapping: map) == "10AGE feat. Kizaru")
        #expect(ArtistNormalizer.rewrite("Kizaru, 10 age", mapping: map) == "Kizaru, 10AGE")
        #expect(ArtistNormalizer.names(in: "AC/DC & Someone") == ["AC/DC", "Someone"])
    }
}

@Suite struct CoverMatchTests {
    @Test func matchesArtistAndTitle() {
        let items: [CoverLookup.Item] = [("Грязь", "Тот день", "https://x/1.jpg")]
        #expect(CoverLookup.match(items, artist: "грязь", title: "тот день", titleOnly: false)?.absoluteString == "https://x/1.jpg")
        #expect(CoverLookup.match([("Ёлка", "Прованс", "https://x/2.jpg")], artist: "Елка", title: "Прованс",
                                  titleOnly: false) != nil)
    }

    @Test func titleOnlyNeedsOneArtistAndLongTitle() {
        let one: [CoverLookup.Item] = [("Пётр Бобров", "Я Горячий Мексиканец", "https://x/1.jpg"),
                                       ("X-SiX", "Я горячий мексиканец (Remix)", "https://x/2.jpg")]
        #expect(CoverLookup.match(one, artist: "горячий мексиканец", title: "я горячий мексиканец", titleOnly: false) == nil)
        #expect(CoverLookup.match(one, artist: "горячий мексиканец", title: "я горячий мексиканец",
                                  titleOnly: true)?.absoluteString == "https://x/1.jpg")
        let two: [CoverLookup.Item] = [("A", "Song Title", "https://x/1.jpg"), ("B", "Song Title", "https://x/2.jpg")]
        #expect(CoverLookup.match(two, artist: "C", title: "Song Title", titleOnly: true) == nil)
        #expect(CoverLookup.match([("A", "Intro", "https://x/1.jpg")], artist: "C", title: "Intro", titleOnly: true) == nil)
    }

    @Test func sameHandlesTranslitTyposAndShortParts() {
        #expect(CoverLookup.same("Вторник", "Vtornik"))
        #expect(CoverLookup.same("Пошлая Молли", "Poshlaja Molli"))
        #expect(CoverLookup.same("Вышел покурить", "vyshel pokurit"))
        #expect(CoverLookup.same("Taste in Men", "Taste In Man"))
        #expect(CoverLookup.same("Boulevard Depo & SP4K", "Boulevard Depo"))
        #expect(!CoverLookup.same("умри", "живи умри гори погасни"))
        #expect(!CoverLookup.same("Ночь", "Дочь"))
    }

    @Test func cleansTitlesAndMojibake() {
        #expect(CoverLookup.cleanTitle("JUICY prod. realmoneyken") == "JUICY")
        #expect(CoverLookup.cleanTitle("NOMINALO slowed + reverb") == "NOMINALO")
        #expect(CoverLookup.cleanTitle("Still Clean #SOUTHNEWS") == "Still Clean")
        #expect(CoverLookup.fixMojibake("Âëàæíûå Âàòðóøêè") == "Влажные Ватрушки")
        #expect(CoverLookup.fixMojibake("La Fine équipe Présente") == "La Fine équipe Présente")
    }
}
