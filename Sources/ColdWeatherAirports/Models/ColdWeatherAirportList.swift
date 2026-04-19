/// FAA designated Cold Temperature Airports — Oct 2, 2025 – Sep 3, 2026.
/// Source: https://aeronav.faa.gov/d-tpp/Cold_Temp_Airports.pdf
/// Identifiers match those used in FAA CIFP (ICAO for K/PA airports, raw FAA ID for others).
enum ColdWeatherAirportList {
    static let identifiers: Set<String> = [
        // Alaska
        "PABT", "PACH", "PACM", "PACX", "PADE", "PADM", "PAEG", "PAFA", "PAFM",
        "PAGH", "PAGM", "PAGS", "PAGX", "PAHC", "PAHV", "PAIK", "PAIL", "PAIW",
        "PAJN", "PAKP", "PAKV", "PAKW", "PAKX", "PAMC", "PAMH", "PAML", "PANC",
        "PANI", "PANO", "PAOB", "PAOR", "PAPG", "PARC", "PARS", "PARY", "PASL",
        "PATE", "PATK", "PAVC", "PAVD", "PAWD", "PAWG", "PFAL", "PFEL", "PFNO",
        "PFKU",
        // California
        "KSVE", "KTRK", "KTVL", "O02",
        // Colorado
        "KAEJ", "KALS", "KASE", "KCAG", "KEEO", "KEGE", "KGNB", "KGUC", "KRIL",
        "KSBS", "KTEX", "20V", "4V0",
        // Idaho
        "KMYL", "KSMN", "KSUN", "KSZT", "65S", "1U7",
        // Indiana
        "KSMD",
        // Iowa
        "KAMW", "KLRJ",
        // Kansas
        "3JC",
        // Kentucky
        "KBYL", "1A6",
        // Maine
        "KIZG", "KPQI", "0B1", "3B1", "52B", "59B", "8B0", "M57",
        // Maryland
        "KCBE",
        // Massachusetts
        "KBAF", "KFIT", "KPSF", "KGBR", "0B5", "7B2",
        // Michigan
        "KIWD", "KTVC",
        // Minnesota
        "KHIB", "KONA", "KSTP", "12D",
        // Montana
        "KBTM", "KBZN", "KCTB", "KEKS", "KGPI", "KHLN", "KLVM", "KMSO", "KWYS",
        "M46", "38S", "3U3",
        // Nevada
        "KCXP", "KEKO", "KRNO", "KRTS", "05U",
        // New Hampshire
        "KBML", "KCNH", "KEEN", "KHIE", "KLEB", "5B9",
        // New Mexico
        "KAXX",
        // New York
        "KCZG", "KDKK", "KELM", "KGFL", "KHTF", "KITH", "KLKP", "KOIC", "KSLK",
        "44N", "N23", "N89",
        // North Carolina
        "KGEV", "KRHP", "1A5", "24A",
        // North Dakota
        "D55",
        // Oregon
        "KBKE", "KLGD", "KLKV", "KMFR", "KRDM", "S33",
        // Pennsylvania
        "KIPT", "KMDT", "KOYM", "KSEG", "22N",
        // South Dakota
        "KFSD", "KSPF",
        // Tennessee
        "0A9", "6A4",
        // Utah
        "KENV", "KHCR", "KLGU", "KMLF", "KRIF", "KSGU", "KSPK", "KVEL", "U55",
        // Vermont
        "KBTV", "KDDH", "KEFK", "KMPV", "KMVL", "KRUT", "KVSF",
        // Virginia
        "KMTV", "KROA",
        // Washington
        "KEAT", "KOMK", "KSFF",
        // West Virginia
        "KEKN", "W99", "3I2",
        // Wisconsin
        "KLNR", "KLSE", "KOVS", "87Y",
        // Wyoming
        "KAFO", "KCOD", "KDWX", "KJAC", "KSHR",
        // Military (FAA-authorized operators)
        "KGTB", "PAEI", "PAFB", "PAIM", "PAKN", "PALU", "PASV", "PATC", "PATL", "PPIZ",
    ]
}
