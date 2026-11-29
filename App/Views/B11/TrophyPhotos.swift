import SwiftUI

// MARK: - Build 11: real trophy photos (owner, IMG_8911)
//
// Free-licensed photos (CC0 / public domain / CC BY / CC BY-SA) of the actual trophies, cropped and set on a dark
// tile, bundled in Assets (Trophies/trophy.<key>) so the cabinet never waits on the network. Authors and licences
// are listed in Settings → Photo credits. No source names anywhere else. A trophy without a free photo keeps our
// own trophy icon (Club World Cup, Serie A, Ligue 1, Saudi titles had none at build time).

enum TrophyPhotos {
    struct Credit: Identifiable { var id: String { key }; let key: String; let title: String; let author: String; let license: String }

    static let credits: [Credit] = [
        Credit(key: "ucl", title: "Champions League trophy", author: "David Flores", license: "CC BY 2.0"),
        Credit(key: "wc", title: "World Cup trophy", author: "Djuradj Vujcic", license: "CC BY 2.0"),
        Credit(key: "usc", title: "Super Cup trophy", author: "Daniel from Glasgow, United Kingdom", license: "CC BY 2.0"),
        Credit(key: "pl", title: "Premier League trophy", author: "Espandero", license: "CC BY-SA 4.0"),
        Credit(key: "laliga", title: "LaLiga trophy", author: "Lisímaco de Egipto", license: "CC0"),
        Credit(key: "bundesliga", title: "Bundesliga shield", author: "JCS", license: "CC BY 3.0"),
        Credit(key: "cdr", title: "Copa del Rey", author: "CarlosVdeHabsburgo", license: "CC BY-SA 4.0"),
        Credit(key: "facup", title: "FA Cup", author: "Ank Kumar", license: "CC BY-SA 4.0"),
        Credit(key: "eflcup", title: "League Cup", author: "FYI2023", license: "CC0"),
        Credit(key: "shield", title: "Community Shield", author: "Seth Whales", license: "CC BY-SA 3.0"),
        Credit(key: "supercopa", title: "Supercopa de España", author: "CarlosVdeHabsburgo", license: "CC BY-SA 4.0"),
        Credit(key: "supercoppa", title: "Supercoppa Italiana", author: "Andrea 93", license: "Public domain"),
        Credit(key: "unl", title: "Nations League trophy", author: "Tkotw12", license: "CC BY-SA 4.0"),
        Credit(key: "euro", title: "Henri Delaunay Trophy", author: "Кирилл Венедиктов", license: "CC BY-SA 3.0"),
        Credit(key: "copa", title: "Copa América trophy", author: "Palácio do Planalto from Brasilia, Brasil", license: "CC BY 2.0"),
        Credit(key: "afccl", title: "AFC Champions League trophy", author: "Mehdi Bolourian", license: "CC BY 4.0"),
        Credit(key: "ballon", title: "Ballon d'Or", author: "Ank Kumar", license: "CC BY-SA 4.0"),
        Credit(key: "uel", title: "Europa League trophy", author: "Damine178", license: "CC BY-SA 4.0"),
        Credit(key: "uecl", title: "Conference League trophy", author: "Hammersfan", license: "CC BY 4.0"),
        Credit(key: "dfb", title: "DFB-Pokal", author: "The original uploader was OAlexander at English Wikipedia.", license: "CC BY-SA 3.0"),
    ]

    /// Asset name for a trophy / award name from the feeds ("Champions League", "UEFA Super Cup", "DFB Pokal" …).
    static func asset(for name: String) -> String? {
        let n = name.lowercased().folding(options: .diacriticInsensitive, locale: .init(identifier: "en_US_POSIX"))
        func has(_ s: String...) -> Bool { s.contains { n.contains($0) } }
        let key: String?
        if has("club world") { key = nil }
        else if has("conference league") { key = "uecl" }
        else if has("europa league", "uefa cup") { key = "uel" }
        else if has("afc champions", "asian champions") { key = "afccl" }
        else if has("champions league", "european cup", "champions cup") && !has("concacaf", "caf ", "women") { key = "ucl" }
        else if has("super cup") && (has("uefa") || n == "super cup") { key = "usc" }
        else if has("world cup") && !has("u-20", "u20", "u-17", "u17", "women", "club", "qualif") { key = "wc" }
        else if has("nations league") { key = "unl" }
        else if has("euro") && !has("europa", "european cup") { key = "euro" }
        else if has("copa america") { key = "copa" }
        else if has("ballon d") { key = "ballon" }
        else if has("community shield", "charity shield") { key = "shield" }
        else if has("efl cup", "league cup", "carabao", "carling") && !has("french", "coupe") { key = "eflcup" }
        else if has("fa cup") { key = "facup" }
        else if has("premier league") && !has("russian", "egyptian", "kuwait", "uae", "ukrain", "scottish", "israeli", "kazakh", "armenian", "belarus", "bahrain", "lebanese", "ghana", "palestin", "syrian", "jordan", "iraq", "welsh", "irish", "bangladesh", "maltese", "nepal", "pakistan", "singapore", "barbados", "kenya", "tanzania", "zambia", "malawi", "uganda", "ethiopia", "eswatini", "botswana", "sierra", "liberia", "gambia", "south africa", "psl") { key = "pl" }
        else if has("supercopa de espana", "spanish super cup") || n == "supercopa" { key = "supercopa" }
        else if has("supercoppa", "italian super cup") { key = "supercoppa" }
        else if has("copa del rey") { key = "cdr" }
        else if has("dfb pokal", "dfb-pokal", "german cup") { key = "dfb" }
        else if has("laliga", "la liga", "primera division") && !has("argentin", "chile", "peru", "uruguay", "paraguay", "boliv", "ecuador", "venezuel", "salvador", "costa rica", "2") { key = "laliga" }
        else if (has("bundesliga") && !has("2. bundesliga", "austria", "osterreich", "women", "frauen")) { key = "bundesliga" }
        else { key = nil }
        return key.map { "trophy." + $0 }
    }
}
