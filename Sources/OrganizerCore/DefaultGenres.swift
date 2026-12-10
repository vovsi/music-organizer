import Foundation

/// Defaults taken from zzz_genre_formatter (genres.txt, KEYWORDS, SKIP_TAGS).
enum DefaultGenres {
    static let text = #"""
Hip-Hop: hip hop, hip-hop, hiphop, rap, rap/hip hop, hip-hop/rap, rap & hip hop, rap and hip-hop, hip-hop & rap, hip hop music, рэп, хип-хоп, русский рэп, russian rap, rusrap, dota rap, trap, trap edm, cloud rap, soundcloud rap, boom bap, memphis rap, grime, uk drill, drill, lo-fi hip-hop, lo-fi hip hop, g-funk, crunk, emo rap, gangsta rap, pop rap, alternative rap, alternative hip-hop, alternative hip hop, abstract hip-hop, abstract hip hop, abstract, east coast hip-hop, east coast hip hop, west coast hip hop, southern hip hop, hardcore hip hop, conscious hip hop, underground hip-hop, underground hip hop, old school hip-hop, instrumental hip-hop, instrumental hip hop, industrial hip-hop, industrial hip hop, comedy hip-hop, comedy hip hop, horrorcore, chopped and screwed, glitch-hop, thug rap
Phonk: phonk, drift phonk, brazilian phonk
Pop: pop, поп, ruspop, russian pop, русская поп-музыка, pop music, pop general, general pop vocal, europop, dance-pop, synthpop, synth-pop, electropop, electro-pop, j-pop, k-pop, ballad, power ballad, vocal, crooner, hyperpop, art pop, folk pop, alternative pop, alt pop, latin pop, bitpop, ambient pop, glitch pop, estrada, эстрада
Alternative: alternative, alternativa, alternativo, alternatif et indé, альтернативная музыка, alternative & indie, indie / alternative, alternative rock, alt. rock, alt.rock, alternative-rock, indie, local-indie, russian indie, indie rock, indie pop, indietronica, bedroom pop, dream pop, grunge, shoegaze, post-rock, noise rock, alternative dance
Rock: rock, рок, russian rock, pop rock, pop-rock, hard rock, art rock, psychedelic, psychedelic rock, progressive rock, neo-progressive rock, blues rock, funk rock, folk rock, experimental rock, industrial rock, aor, classic rock, soft rock, rockabilly
Punk: punk, punk rock, pop punk, ska punk, ska-punk, garage punk, folk punk, horror punk, alternative punk, emo, hardcore, breakpunk, dance-punk, scenecore, post-hardcore
Post-Punk: post-punk, post punk, dark post-punk, new wave, coldwave, darkwave, wave, gothic rock, punk - new wave
Metal: metal, heavy metal, thrash metal, black metal, death metal, melodic death metal, folk metal, gothic metal, symphonic metal, industrial metal, alternative metal, nu metal, metalcore, deathcore, grindcore, trancecore, viking metal, metal rock, idiotic dance metal
Electronic: electronic, electro, industrial, ebm, electronica, electrónica, électronique, электронная, электронная музыка, electronic dance music, edm, electronic - dance, electronic ／ dance ／ pop, electro & electronic, electro & dance, dance and electronica, idm, experimental electronic, synthwave, chiptune, 8bit, 8 bit, dubstep, uk garage, garage, uk funky, bass, bassline, future bass, folktronica, analog, maidcore, baroquecore, broken beat, cosmic - balearic wobble
Dance: dance, dance music, eurodance, euro house, euro-house, eurobeat, disco, nu-disco, nu disco, italo-disco, eurodisco, hardbass, club
House: house, deep house, tech house, electro house, progressive house, organic house, funky house, future house, chill house, tropical house, hard house, g-house
Techno: techno, acid, acid techno, rave
Trance: trance, vocal trance, progressive trance, hard trance
Drum & Bass: drum & bass, drum and bass, drum n bass, dnb, atmospheric drum and bass, jungle, breakcore, breaks
Ambient: ambient, ambient music, dark ambient, new age, relaxation
Downtempo: downtempo, trip-hop, trip hop, lo-fi, lofi, chillout, lounge, future beats
Witch House: witch house, witch pop, crushwave, hardwave
Experimental: experimental, avant-garde, noise, free improvisation, cut-up
R&B: r&b, rnb, rhythm & blues, soul and r&b, contemporary r&b, alternative r&b, soul, funk, soul & funk, slow jam
Reggae: reggae, レゲエ, dub, dancehall, ska, roots reggae
Folk: folk, neofolk, dark folk, folklore, indie folk, contemporary folk, country, americana, singer-songwriter, singer & songwriter
Jazz & Blues: jazz, jazz & blues, scat, blues, swing
Classical: classical, classique, western classical, classical medieval, piano
Soundtrack: soundtrack, film, films, game, game soundtrack, films/games, film scores, score
Chanson: chanson, russian chanson, шансон
Latin: latin, latin music, reggaeton, brazilian funk, sabrosura
World: world, general world, african music, afrobeat, manele, sevdalinka
Comedy: comedy, humour, spoken word
"""#

    static let keywords: [(String, String)] = [
        ("phonk", "Phonk"), ("witch", "Witch House"), ("metal", "Metal"), ("core", "Metal"), ("post-punk", "Post-Punk"),
        ("punk", "Punk"), ("hip", "Hip-Hop"), ("rap", "Hip-Hop"), ("trap", "Hip-Hop"), ("drill", "Hip-Hop"),
        ("drum", "Drum & Bass"), ("jungle", "Drum & Bass"), ("house", "House"), ("techno", "Techno"),
        ("trance", "Trance"), ("ambient", "Ambient"), ("chill", "Downtempo"), ("lo-fi", "Downtempo"),
        ("indie", "Alternative"), ("alternat", "Alternative"), ("shoegaze", "Alternative"), ("grunge", "Alternative"),
        ("wave", "Post-Punk"), ("rock", "Rock"), ("disco", "Dance"), ("dance", "Dance"), ("step", "Electronic"),
        ("garage", "Electronic"), ("bass", "Electronic"), ("electr", "Electronic"), ("synth", "Pop"), ("pop", "Pop"),
        ("r&b", "R&B"), ("soul", "R&B"), ("funk", "R&B"), ("reggae", "Reggae"), ("ska", "Reggae"), ("dub", "Reggae"),
        ("folk", "Folk"), ("country", "Folk"), ("jazz", "Jazz & Blues"), ("blues", "Jazz & Blues"),
        ("classical", "Classical"), ("orchestra", "Classical"), ("soundtrack", "Soundtrack"), ("score", "Soundtrack"),
        ("chanson", "Chanson"), ("шансон", "Chanson"), ("latin", "Latin"), ("reggaeton", "Latin"),
        ("world", "World"), ("african", "World"), ("comedy", "Comedy"), ("experimental", "Experimental"),
        ("noise", "Experimental"), ("рэп", "Hip-Hop"), ("рок", "Rock"), ("поп", "Pop"),
    ]

    static let ignoredTags = [
        "kids", "russian", "british", "american", "seen live", "male vocalists", "female vocalists",
        "ukrainian", "german", "french", "soviet", "russia", "ussr", "usa", "uk", "favorites", "vocal",
        "instrumental", "composer", "producer", "singer", "00s", "90s", "80s", "2000s", "2010s",
    ]
}
