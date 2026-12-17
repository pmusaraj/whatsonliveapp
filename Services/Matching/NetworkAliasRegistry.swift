import Foundation
import os

enum NetworkAliasRegistry {
    private struct RemoteAliasStore: Sendable {
        var regionAliases: [BroadcastRegion: [String: String]] = [:]
        var globalAliases: [String: String] = [:]
        var regionXMLTVAliases: [BroadcastRegion: [String: String]] = [:]
        var globalXMLTVAliases: [String: String] = [:]
    }

    private static let remoteAliasStorage = OSAllocatedUnfairLock(initialState: RemoteAliasStore())
    private static let alphanumerics = CharacterSet.alphanumerics

    private static let trailingLookupSuffixes: Set<String> = [
        "us", "usa", "uk", "gb", "ca", "can", "qc",
        "fr", "es", "esp", "sp", "pt", "de", "ger"
    ]

    static func resolve(cleanedName: String, region: BroadcastRegion) -> String? {
        let key = canonicalLookupKey(cleanedName)
        guard !key.isEmpty else { return nil }

        if let regionSpecific = regionSpecificAliases[region]?[key] {
            return regionSpecific
        }

        let remoteMatch: (regionID: String?, globalID: String?) = remoteAliasStorage.withLock { store in
            (store.regionAliases[region]?[key], store.globalAliases[key])
        }
        if let remoteRegionID = remoteMatch.regionID {
            return remoteRegionID
        }

        if let globalMatch = globalAliases[key] {
            return disambiguateGlobalMatch(globalMatch, region: region)
        }

        if let remoteGlobalID = remoteMatch.globalID {
            return disambiguateGlobalMatch(remoteGlobalID, region: region)
        }

        return nil
    }

    static func resolveXMLTVChannelID(cleanedName: String, region: BroadcastRegion) -> String? {
        let key = canonicalLookupKey(cleanedName)
        guard !key.isEmpty else { return nil }

        return remoteAliasStorage.withLock { store in
            if region != .other, let regional = store.regionXMLTVAliases[region]?[key] {
                return regional
            }
            return store.globalXMLTVAliases[key]
        }
    }

    static func installRemoteAliases(_ entries: [HeyWhatsOnChannelAliasDTO]) {
        var regionAliases: [BroadcastRegion: [String: String]] = [:]
        var globalAliasesMap: [String: String] = [:]
        var regionXMLTVAliases: [BroadcastRegion: [String: String]] = [:]
        var globalXMLTVAliases: [String: String] = [:]
        var deferredTargetEntries: [(region: BroadcastRegion, strippedXMLTV: String, targetKey: String)] = []
        deferredTargetEntries.reserveCapacity(entries.count)

        for entry in entries {
            let region = BroadcastRegion(countryCode: entry.country)
            let cleanedAlias = ChannelNormalizer.cleanedNameOnly(from: entry.alias)
            let keys = Set(
                [
                    canonicalLookupKey(cleanedAlias),
                    entry.normalizedAlias.map(canonicalLookupKey) ?? ""
                ].filter { !$0.isEmpty }
            )

            let strippedXMLTV = HeyWhatsOnClient.stripProviderPrefix(from: entry.targetXmltvId)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !strippedXMLTV.isEmpty {
                for lookupKey in keys {
                    if region == .other {
                        if globalXMLTVAliases[lookupKey] == nil {
                            globalXMLTVAliases[lookupKey] = strippedXMLTV
                        }
                    } else if regionXMLTVAliases[region, default: [:]][lookupKey] == nil {
                        regionXMLTVAliases[region, default: [:]][lookupKey] = strippedXMLTV
                    }
                }
            }

            let explicitCanonical = (entry.canonicalNetworkId?.isEmpty == false) ? entry.canonicalNetworkId : nil
            var cachedTargetKey: String?
            if !strippedXMLTV.isEmpty || explicitCanonical == nil {
                let cleanedTarget = ChannelNormalizer.cleanedNameOnly(from: entry.targetName)
                cachedTargetKey = canonicalLookupKey(cleanedTarget)
            }

            if !strippedXMLTV.isEmpty, let targetKey = cachedTargetKey, !targetKey.isEmpty {
                deferredTargetEntries.append((region: region, strippedXMLTV: strippedXMLTV, targetKey: targetKey))
            }

            let canonicalID: String? = if let explicitCanonical {
                explicitCanonical
            } else if let targetKey = cachedTargetKey {
                resolveBuiltIn(lookupKey: targetKey, region: region)
            } else {
                nil
            }
            guard let canonicalID, !canonicalID.isEmpty else { continue }

            for lookupKey in keys {
                if region == .other {
                    if globalAliasesMap[lookupKey] == nil {
                        globalAliasesMap[lookupKey] = canonicalID
                    }
                } else {
                    if regionAliases[region, default: [:]][lookupKey] == nil {
                        regionAliases[region, default: [:]][lookupKey] = canonicalID
                    }
                }
            }
        }

        // Second pass: index targetName for XMLTV lookup only if no explicit alias claimed that key.
        for item in deferredTargetEntries {
            if item.region == .other {
                if globalXMLTVAliases[item.targetKey] == nil {
                    globalXMLTVAliases[item.targetKey] = item.strippedXMLTV
                }
            } else if regionXMLTVAliases[item.region, default: [:]][item.targetKey] == nil {
                regionXMLTVAliases[item.region, default: [:]][item.targetKey] = item.strippedXMLTV
            }
        }

        let finalRegionAliases = regionAliases
        let finalGlobalAliases = globalAliasesMap
        let finalRegionXMLTVAliases = regionXMLTVAliases
        let finalGlobalXMLTVAliases = globalXMLTVAliases
        remoteAliasStorage.withLock { store in
            store.regionAliases = finalRegionAliases
            store.globalAliases = finalGlobalAliases
            store.regionXMLTVAliases = finalRegionXMLTVAliases
            store.globalXMLTVAliases = finalGlobalXMLTVAliases
        }
    }

    static func clearRemoteAliases() {
        remoteAliasStorage.withLock { store in
            store.regionAliases.removeAll()
            store.globalAliases.removeAll()
            store.regionXMLTVAliases.removeAll()
            store.globalXMLTVAliases.removeAll()
        }
    }

    private static func resolveBuiltIn(lookupKey key: String, region: BroadcastRegion) -> String? {
        guard !key.isEmpty else { return nil }
        if let regionSpecific = regionSpecificAliases[region]?[key] {
            return regionSpecific
        }
        if let globalMatch = globalAliases[key] {
            return disambiguateGlobalMatch(globalMatch, region: region)
        }
        return nil
    }

    static func canonicalLookupKey(_ input: String) -> String {
        let folded: String = if input.utf8.allSatisfy({ $0 < 128 }) {
            input.lowercased()
        } else {
            input
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .lowercased()
        }

        let replacedPlus = folded
            .replacing("+", with: " plus ")
            .replacing("&", with: " and ")

        var result = ""
        result.reserveCapacity(replacedPlus.count)
        var previousWasSpace = true
        var lastWasDigit = false

        for scalar in replacedPlus.unicodeScalars {
            let value = scalar.value
            let isASCIIAlpha = (value >= 97 && value <= 122)
            let isASCIIDigit = (value >= 48 && value <= 57)
            if isASCIIAlpha || isASCIIDigit || alphanumerics.contains(scalar) {
                let char = Character(scalar)
                let currentIsDigit = isASCIIDigit || (!isASCIIAlpha && char.isNumber)
                if !previousWasSpace && lastWasDigit != currentIsDigit {
                    result.append(" ")
                }
                result.append(isASCIIAlpha || isASCIIDigit ? char : Character(String(char).lowercased()))
                previousWasSpace = false
                lastWasDigit = currentIsDigit
            } else if !previousWasSpace {
                result.append(" ")
                previousWasSpace = true
                lastWasDigit = false
            }
        }

        var tokens = result
            .split(separator: " ")
            .map(String.init)

        // Strip trailing version ("v 1".."v 4") and trailing region tokens ("1 fr" -> "1", "tsn 1 ca" -> "tsn 1")
        while tokens.count >= 3,
              tokens[tokens.count - 2] == "v",
              tokens[tokens.count - 1].allSatisfy(\.isNumber) {
            tokens.removeLast(2)
        }
        while tokens.count > 1,
              let last = tokens.last,
              trailingLookupSuffixes.contains(last) {
            tokens.removeLast()
        }

        return tokens.joined(separator: " ")
    }

    private static func disambiguateGlobalMatch(_ baseID: String, region: BroadcastRegion) -> String {
        switch baseID {
        case "eurosport_1":
            region == .other ? "eurosport_1" : "eurosport_1_\(region.rawValue.lowercased())"
        case "eurosport_2":
            region == .other ? "eurosport_2" : "eurosport_2_\(region.rawValue.lowercased())"
        case "dazn_1":
            region == .other ? "dazn_1" : "dazn_1_\(region.rawValue.lowercased())"
        case "dazn_2":
            region == .other ? "dazn_2" : "dazn_2_\(region.rawValue.lowercased())"
        case "dazn_3":
            region == .other ? "dazn_3" : "dazn_3_\(region.rawValue.lowercased())"
        case "dazn_4":
            region == .other ? "dazn_4" : "dazn_4_\(region.rawValue.lowercased())"
        case "dazn_5":
            region == .other ? "dazn_5" : "dazn_5_\(region.rawValue.lowercased())"
        case "dazn_6":
            region == .other ? "dazn_6" : "dazn_6_\(region.rawValue.lowercased())"
        default:
            baseID
        }
    }

    private static let regionSpecificAliases: [BroadcastRegion: [String: String]] = [
        .us: [
            "espn": "espn_us",
            "espn 1": "espn_us",
            "espn 2": "espn2_us",
            "espn u": "espnu_us",
            "espnu": "espnu_us",
            "espn news": "espnews_us",
            "espnews": "espnews_us",
            "espn plus": "espn_plus_us",
            "espn deportes": "espn_deportes_us",
            "fox sports 1": "fs1_us",
            "fs 1": "fs1_us",
            "fox sports 2": "fs2_us",
            "fs 2": "fs2_us",
            "cbs": "cbs_us",
            "cbs sports": "cbs_sports_us",
            "cbs sports network": "cbs_sports_us",
            "cbssn": "cbs_sports_us",
            "abc": "abc_us",
            "nbc": "nbc_us",
            "fox": "fox_us",
            "usa": "usa_network_us",
            "usa network": "usa_network_us",
            "tnt": "tnt_us",
            "tbs": "tbs_us",
            "trutv": "trutv_us",
            "peacock": "peacock_us",
            "nba tv": "nba_tv_us",
            "nfl network": "nfl_network_us",
            "nfl redzone": "nfl_redzone_us",
            "redzone": "nfl_redzone_us",
            "nhl network": "nhl_network_us",
            "mlb network": "mlb_network_us",
            "mls season pass": "mls_season_pass_us",
            "golf channel": "golf_channel_us",
            "tennis channel": "tennis_channel_us",
            "the tennis channel": "tennis_channel_us",
            "bein sports": "bein_sports_us"
        ],
        .uk: [
            "sky sports main event": "sky_sports_main_event_uk",
            "sky sp main event": "sky_sports_main_event_uk",
            "sky sports premier league": "sky_sports_premier_league_uk",
            "sky sp premier league": "sky_sports_premier_league_uk",
            "sky sports pl": "sky_sports_premier_league_uk",
            "sky sports football": "sky_sports_football_uk",
            "sky sp football": "sky_sports_football_uk",
            "sky sports f 1": "sky_sports_f1_uk",
            "sky sports arena": "sky_sports_arena_uk",
            "sky sports action": "sky_sports_action_uk",
            "sky sports cricket": "sky_sports_cricket_uk",
            "sky sports golf": "sky_sports_golf_uk",
            "sky sports nfl": "sky_sports_nfl_uk",
            "sky sports tennis": "sky_sports_tennis_uk",
            "sky sports news": "sky_sports_news_uk",
            "sky sports plus": "sky_sports_plus_uk",
            "tnt sports 1": "tnt_sports_1_uk",
            "tnt sport 1": "tnt_sports_1_uk",
            "bt sport 1": "tnt_sports_1_uk",
            "bt sports 1": "tnt_sports_1_uk",
            "tnt sports 2": "tnt_sports_2_uk",
            "tnt sport 2": "tnt_sports_2_uk",
            "bt sport 2": "tnt_sports_2_uk",
            "bt sports 2": "tnt_sports_2_uk",
            "tnt sports 3": "tnt_sports_3_uk",
            "tnt sport 3": "tnt_sports_3_uk",
            "bt sport 3": "tnt_sports_3_uk",
            "bt sports 3": "tnt_sports_3_uk",
            "tnt sports 4": "tnt_sports_4_uk",
            "tnt sport 4": "tnt_sports_4_uk",
            "bt sport 4": "tnt_sports_4_uk",
            "bt sports 4": "tnt_sports_4_uk",
            "premier sports 1": "premier_sports_1_uk",
            "premier sport 1": "premier_sports_1_uk",
            "premier sport": "premier_sports_1_uk",
            "premier sports 2": "premier_sports_2_uk",
            "premier sport 2": "premier_sports_2_uk",
            "bbc 1": "bbc_one_uk",
            "bbc one": "bbc_one_uk",
            "bbc 2": "bbc_two_uk",
            "bbc two": "bbc_two_uk",
            "itv 1": "itv_1_uk",
            "itv": "itv_1_uk",
            "itv 4": "itv_4_uk"
        ],
        .ca: [
            "tsn 1": "tsn_1_ca",
            "tsn 2": "tsn_2_ca",
            "tsn 3": "tsn_3_ca",
            "tsn 4": "tsn_4_ca",
            "tsn 5": "tsn_5_ca",
            "sportsnet": "sportsnet_ontario_ca",
            "sports net": "sportsnet_ontario_ca",
            "sportsnet ontario": "sportsnet_ontario_ca",
            "sports net ontario": "sportsnet_ontario_ca",
            "sportsnet east": "sportsnet_east_ca",
            "sports net east": "sportsnet_east_ca",
            "sportsnet west": "sportsnet_west_ca",
            "sports net west": "sportsnet_west_ca",
            "sportsnet pacific": "sportsnet_pacific_ca",
            "sports net pacific": "sportsnet_pacific_ca",
            "sportsnet one": "sportsnet_one_ca",
            "sports net one": "sportsnet_one_ca",
            "sportsnet 1": "sportsnet_one_ca",
            "sports net 1": "sportsnet_one_ca",
            "sportsnet 360": "sportsnet_360_ca",
            "sports net 360": "sportsnet_360_ca",
            "sportsnet world": "sportsnet_world_ca",
            "sports net world": "sportsnet_world_ca",
            "rds": "rds_ca",
            "rds reseau des sports": "rds_ca",
            "rds 2": "rds_2_ca",
            "rds info": "rds_info_ca",
            "tva sports": "tva_sports_ca",
            "tva sports 1": "tva_sports_ca",
            "tva sports 2": "tva_sports_2_ca",
            "bein sports canada": "bein_sports_ca",
            "bein sports": "bein_sports_ca",
            "dazn": "dazn_ca",
            "fubo": "fubo_ca",
            "cbc": "cbc_ca"
        ],
        .fr: [
            "canal plus": "canal_plus_fr",
            "canal": "canal_plus_fr",
            "canal plus foot": "canal_plus_foot_fr",
            "canal foot": "canal_plus_foot_fr",
            "canal plus premier league": "canal_plus_premier_league_fr",
            "canal plus sport": "canal_plus_sport_fr",
            "canal plus sport 360": "canal_plus_sport_360_fr",
            "canal sport 360": "canal_plus_sport_360_fr",
            "canal plus live 1": "canal_plus_live_1_fr",
            "canal plus live 2": "canal_plus_live_2_fr",
            "canal plus live 3": "canal_plus_live_3_fr",
            "bein sports 1": "bein_sports_1_fr",
            "bein sport 1": "bein_sports_1_fr",
            "bein sports 2": "bein_sports_2_fr",
            "bein sport 2": "bein_sports_2_fr",
            "bein sports 3": "bein_sports_3_fr",
            "bein sport 3": "bein_sports_3_fr",
            "bein sports max 4": "bein_sports_max_4_fr",
            "bein sports max 5": "bein_sports_max_5_fr",
            "bein sports max 6": "bein_sports_max_6_fr",
            "bein sports max 7": "bein_sports_max_7_fr",
            "bein sports max 8": "bein_sports_max_8_fr",
            "bein sports max 9": "bein_sports_max_9_fr",
            "bein sports max 10": "bein_sports_max_10_fr",
            "rmc sport 1": "rmc_sport_1_fr",
            "rmc sport 2": "rmc_sport_2_fr",
            "rmc sport live 3": "rmc_sport_3_fr",
            "rmc sport 3": "rmc_sport_3_fr",
            "rmc sport live 4": "rmc_sport_4_fr",
            "rmc sport 4": "rmc_sport_4_fr",
            "rmc sport access": "rmc_sport_access_fr",
            "tf 1": "tf1_fr",
            "france 2": "france_2_fr",
            "france 3": "france_3_fr",
            "m 6": "m6_fr",
            "l equipe": "lequipe_fr",
            "lequipe": "lequipe_fr"
        ],
        .es: [
            "m laliga": "movistar_laliga_es",
            "m plus laliga": "movistar_laliga_es",
            "movistar laliga": "movistar_laliga_es",
            "m laliga 2": "movistar_laliga_2_es",
            "movistar laliga 2": "movistar_laliga_2_es",
            "m laliga 3": "movistar_laliga_3_es",
            "movistar laliga 3": "movistar_laliga_3_es",
            "dazn laliga": "dazn_laliga_es",
            "dazn laliga 2": "dazn_laliga_2_es",
            "m liga de campeones": "movistar_campeones_es",
            "m plus liga de campeones": "movistar_campeones_es",
            "movistar liga de campeones": "movistar_campeones_es",
            "liga de campeones": "movistar_campeones_es",
            "m liga de campeones 2": "movistar_campeones_2_es",
            "movistar liga de campeones 2": "movistar_campeones_2_es",
            "m liga de campeones 3": "movistar_campeones_3_es",
            "movistar liga de campeones 3": "movistar_campeones_3_es",
            "movistar deportes": "movistar_deportes_es",
            "m deportes": "movistar_deportes_es",
            "m plus deportes": "movistar_deportes_es",
            "canal plus deportes": "movistar_deportes_es",
            "canal plus deportes 2": "movistar_deportes_2_es",
            "movistar deportes 2": "movistar_deportes_2_es",
            "canal vamos": "movistar_vamos_es",
            "vamos": "movistar_vamos_es",
            "movistar vamos": "movistar_vamos_es",
            "laliga tv hypermotion": "laliga_hypermotion_es",
            "laligatv hypermotion": "laliga_hypermotion_es",
            "dazn f 1": "dazn_f1_es",
            "dazn formula 1": "dazn_f1_es",
            "bein sport": "bein_sports_es",
            "bein sports": "bein_sports_es",
            "teledeporte": "teledeporte_es",
            "tdp": "teledeporte_es",
            "la 1": "la_1_es",
            "tve 1": "la_1_es"
        ],
        .pt: [
            "sport tv 1": "sport_tv_1_pt",
            "sporttv 1": "sport_tv_1_pt",
            "sptv 1": "sport_tv_1_pt",
            "sport tv 2": "sport_tv_2_pt",
            "sporttv 2": "sport_tv_2_pt",
            "sptv 2": "sport_tv_2_pt",
            "sport tv 3": "sport_tv_3_pt",
            "sporttv 3": "sport_tv_3_pt",
            "sptv 3": "sport_tv_3_pt",
            "sport tv 4": "sport_tv_4_pt",
            "sporttv 4": "sport_tv_4_pt",
            "sptv 4": "sport_tv_4_pt",
            "sport tv 5": "sport_tv_5_pt",
            "sporttv 5": "sport_tv_5_pt",
            "sptv 5": "sport_tv_5_pt",
            "sport tv 6": "sport_tv_6_pt",
            "sporttv 6": "sport_tv_6_pt",
            "sptv 6": "sport_tv_6_pt",
            "sport tv 7": "sport_tv_7_pt",
            "sporttv 7": "sport_tv_7_pt",
            "sptv 7": "sport_tv_7_pt",
            "sport tv plus": "sport_tv_plus_pt",
            "sporttv plus": "sport_tv_plus_pt",
            "dazn eleven 1": "dazn_1_pt",
            "eleven sports 1": "dazn_1_pt",
            "eleven 1": "dazn_1_pt",
            "dazn eleven 2": "dazn_2_pt",
            "eleven sports 2": "dazn_2_pt",
            "eleven 2": "dazn_2_pt",
            "dazn eleven 3": "dazn_3_pt",
            "eleven sports 3": "dazn_3_pt",
            "eleven 3": "dazn_3_pt",
            "dazn eleven 4": "dazn_4_pt",
            "eleven sports 4": "dazn_4_pt",
            "eleven 4": "dazn_4_pt",
            "dazn eleven 5": "dazn_5_pt",
            "eleven sports 5": "dazn_5_pt",
            "eleven 5": "dazn_5_pt",
            "dazn eleven 6": "dazn_6_pt",
            "eleven sports 6": "dazn_6_pt",
            "eleven 6": "dazn_6_pt",
            "btv": "btv_pt",
            "benfica tv": "btv_pt",
            "sporting tv": "sporting_tv_pt",
            "rtp 1": "rtp_1_pt",
            "sic": "sic_pt",
            "tvi": "tvi_pt"
        ],
        .de: [
            "sky sport bundesliga": "sky_sport_bundesliga_1_de",
            "sky sport bundesliga 1": "sky_sport_bundesliga_1_de",
            "sky bundesliga 1": "sky_sport_bundesliga_1_de",
            "sky sport bundesliga 2": "sky_sport_bundesliga_2_de",
            "sky bundesliga 2": "sky_sport_bundesliga_2_de",
            "sky sport top event": "sky_sport_top_event_de",
            "sky sport premier league": "sky_sport_premier_league_de",
            "sky sport f 1": "sky_sport_f1_de",
            "sky sport golf": "sky_sport_golf_de",
            "sky sport news": "sky_sport_news_de",
            "sky sport tennis": "sky_sport_tennis_de",
            "sky sport 1": "sky_sport_1_de",
            "sky sport 2": "sky_sport_2_de",
            "sky sport 3": "sky_sport_3_de",
            "sky sport 4": "sky_sport_4_de",
            "sportdigital fussball": "sportdigital_fussball_de",
            "sportdigital": "sportdigital_fussball_de",
            "rtl": "rtl_de",
            "ard": "ard_de",
            "das erste": "ard_de",
            "zdf": "zdf_de",
            "sat 1": "sat1_de",
            "prosieben": "prosieben_de",
            "sport 1": "sport1_de",
            "magentasport": "magentasport_de",
            "magenta sport": "magentasport_de"
        ]
    ]

    private static let globalAliases: [String: String] = [
        "espn": "espn_us",
        "espn 2": "espn2_us",
        "espnu": "espnu_us",
        "espnews": "espnews_us",
        "espn plus": "espn_plus_us",
        "espn deportes": "espn_deportes_us",
        "fox sports 1": "fs1_us",
        "fox sports 2": "fs2_us",
        "nba tv": "nba_tv_us",
        "nfl network": "nfl_network_us",
        "nfl redzone": "nfl_redzone_us",
        "nhl network": "nhl_network_us",
        "mlb network": "mlb_network_us",
        "mls season pass": "mls_season_pass_us",
        "sky sports main event": "sky_sports_main_event_uk",
        "sky sports premier league": "sky_sports_premier_league_uk",
        "sky sports football": "sky_sports_football_uk",
        "sky sports f 1": "sky_sports_f1_uk",
        "sky sports cricket": "sky_sports_cricket_uk",
        "sky sports golf": "sky_sports_golf_uk",
        "sky sports nfl": "sky_sports_nfl_uk",
        "sky sports news": "sky_sports_news_uk",
        "tnt sports 1": "tnt_sports_1_uk",
        "tnt sports 2": "tnt_sports_2_uk",
        "tnt sports 3": "tnt_sports_3_uk",
        "tnt sports 4": "tnt_sports_4_uk",
        "bt sport 1": "tnt_sports_1_uk",
        "bt sport 2": "tnt_sports_2_uk",
        "bt sport 3": "tnt_sports_3_uk",
        "bt sport 4": "tnt_sports_4_uk",
        "premier sports 1": "premier_sports_1_uk",
        "premier sports 2": "premier_sports_2_uk",
        "tsn 1": "tsn_1_ca",
        "tsn 2": "tsn_2_ca",
        "tsn 3": "tsn_3_ca",
        "tsn 4": "tsn_4_ca",
        "tsn 5": "tsn_5_ca",
        "sportsnet ontario": "sportsnet_ontario_ca",
        "sports net ontario": "sportsnet_ontario_ca",
        "sportsnet east": "sportsnet_east_ca",
        "sportsnet west": "sportsnet_west_ca",
        "sportsnet pacific": "sportsnet_pacific_ca",
        "sportsnet one": "sportsnet_one_ca",
        "sportsnet 360": "sportsnet_360_ca",
        "sportsnet world": "sportsnet_world_ca",
        "rds": "rds_ca",
        "rds 2": "rds_2_ca",
        "tva sports": "tva_sports_ca",
        "tva sports 2": "tva_sports_2_ca",
        "canal plus": "canal_plus_fr",
        "canal plus foot": "canal_plus_foot_fr",
        "canal plus sport": "canal_plus_sport_fr",
        "canal plus sport 360": "canal_plus_sport_360_fr",
        "rmc sport 1": "rmc_sport_1_fr",
        "rmc sport 2": "rmc_sport_2_fr",
        "m laliga": "movistar_laliga_es",
        "movistar laliga": "movistar_laliga_es",
        "dazn laliga": "dazn_laliga_es",
        "dazn laliga 2": "dazn_laliga_2_es",
        "movistar liga de campeones": "movistar_campeones_es",
        "m liga de campeones": "movistar_campeones_es",
        "movistar deportes": "movistar_deportes_es",
        "sport tv 1": "sport_tv_1_pt",
        "sport tv 2": "sport_tv_2_pt",
        "sport tv 3": "sport_tv_3_pt",
        "sport tv 4": "sport_tv_4_pt",
        "sport tv 5": "sport_tv_5_pt",
        "sport tv 6": "sport_tv_6_pt",
        "sport tv 7": "sport_tv_7_pt",
        "sport tv plus": "sport_tv_plus_pt",
        "btv": "btv_pt",
        "sky sport bundesliga 1": "sky_sport_bundesliga_1_de",
        "sky sport bundesliga": "sky_sport_bundesliga_1_de",
        "sky sport top event": "sky_sport_top_event_de",
        "sky sport premier league": "sky_sport_premier_league_de",
        "sky sport f 1": "sky_sport_f1_de",
        "sportdigital fussball": "sportdigital_fussball_de",
        "eurosport 1": "eurosport_1",
        "eurosport 2": "eurosport_2",
        "dazn 1": "dazn_1",
        "dazn 2": "dazn_2",
        "dazn 3": "dazn_3",
        "dazn 4": "dazn_4",
        "dazn 5": "dazn_5",
        "dazn 6": "dazn_6"
    ]
}
