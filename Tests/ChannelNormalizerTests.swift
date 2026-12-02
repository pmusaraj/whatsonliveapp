import Testing
@testable import WhatsOnLive

@Suite("ChannelNormalizer", .serialized)
struct ChannelNormalizerTests {
    @Test("Extracts region, quality, fps, and canonical network across 7 target regions")
    func parsesTargetRegionsAndTags() {
        let uk = ChannelNormalizer.normalize(name: "UK: Sky Sports Premier League UHD 50fps RAW", categoryName: "UK Sports")
        #expect(uk.region == .uk)
        #expect(uk.resolutionTier == .uhd4K)
        #expect(uk.fpsHint == 50)
        #expect(uk.isRaw)
        #expect(uk.canonicalNetworkID == "sky_sports_premier_league_uk")

        let es = ChannelNormalizer.normalize(name: "SP | Movistar LaLiga FHD", categoryName: "Spain Sports")
        #expect(es.region == .es)
        #expect(es.resolutionTier == .fhd)
        #expect(es.canonicalNetworkID == "movistar_laliga_es")

        let pt = ChannelNormalizer.normalize(name: "PT | DAZN Eleven 1 HD", categoryName: "Portugal Desporto")
        #expect(pt.region == .pt)
        #expect(pt.resolutionTier == .hd)
        #expect(pt.canonicalNetworkID == "dazn_1_pt")

        let fr = ChannelNormalizer.normalize(name: "FR: CANAL+FOOT 4K", categoryName: "France Sport")
        #expect(fr.region == .fr)
        #expect(fr.resolutionTier == .uhd4K)
        #expect(fr.canonicalNetworkID == "canal_plus_foot_fr")

        let de = ChannelNormalizer.normalize(name: "DE| Sky Sport Bundesliga 1 FHD", categoryName: "Germany Sport")
        #expect(de.region == .de)
        #expect(de.resolutionTier == .fhd)
        #expect(de.canonicalNetworkID == "sky_sport_bundesliga_1_de")

        let ca = ChannelNormalizer.normalize(name: "CA | TSN 4 FHD 60FPS", categoryName: "Canada Sports")
        #expect(ca.region == .ca)
        #expect(ca.fpsHint == 60)
        #expect(ca.canonicalNetworkID == "tsn_4_ca")
    }

    @Test("Distinguishes ESPN variants and numbered channels cleanly")
    func disambiguatesNumberedNetworks() {
        let espn1 = ChannelNormalizer.normalize(name: "US | ESPN FHD", categoryName: "US Sports")
        let espn2 = ChannelNormalizer.normalize(name: "US | ESPN 2 FHD", categoryName: "US Sports")
        let espnPlus = ChannelNormalizer.normalize(name: "US | ESPN+ HD", categoryName: "US Sports")

        #expect(espn1.canonicalNetworkID == "espn_us")
        #expect(espn2.canonicalNetworkID == "espn2_us")
        #expect(espnPlus.canonicalNetworkID == "espn_plus_us")

        let sportTV1 = ChannelNormalizer.normalize(name: "PT: Sport TV1 HD", categoryName: "Portugal")
        let sportTV2 = ChannelNormalizer.normalize(name: "PT: Sport TV2 HD", categoryName: "Portugal")
        #expect(sportTV1.canonicalNetworkID == "sport_tv_1_pt")
        #expect(sportTV2.canonicalNetworkID == "sport_tv_2_pt")
    }

    @Test("Handles compound provider prefixes, hyphens, hashes, and trailing region or version tokens")
    func normalizesCompoundProviderFormats() {
        let tsn1 = ChannelNormalizer.normalize(name: "Canada- TSN 1 HD CA", categoryName: "Canada")
        #expect(tsn1.region == .ca)
        #expect(tsn1.cleanedName == "TSN 1")
        #expect(tsn1.canonicalNetworkID == "tsn_1_ca")

        let rds = ChannelNormalizer.normalize(name: "Canada- RDS QC", categoryName: "Canada")
        #expect(rds.region == .ca)
        #expect(rds.cleanedName == "RDS")
        #expect(rds.canonicalNetworkID != nil)

        let sportsnetOntario = ChannelNormalizer.normalize(name: "Canada- Sports Net Ontario HD", categoryName: "Canada")
        let sportsnetOntarioExpected = ChannelNormalizer.normalize(name: "CA | Sportsnet Ontario", categoryName: "Canada")
        #expect(sportsnetOntario.region == .ca)
        #expect(sportsnetOntario.canonicalNetworkID != nil)
        #expect(sportsnetOntario.canonicalNetworkID == sportsnetOntarioExpected.canonicalNetworkID)

        let canalFoot = ChannelNormalizer.normalize(name: "FR-SP:Canal+ Foot", categoryName: "French Sports")
        let canalFootExpected = ChannelNormalizer.normalize(name: "FR | Canal+ Foot", categoryName: "France")
        #expect(canalFoot.region == .fr)
        #expect(canalFoot.canonicalNetworkID != nil)
        #expect(canalFoot.canonicalNetworkID == canalFootExpected.canonicalNetworkID)

        let beinFR = ChannelNormalizer.normalize(name: "FR-SP:Bein-Sports-1FR V2", categoryName: "French Sports")
        let beinFRExpected = ChannelNormalizer.normalize(name: "FR | beIN Sports 1", categoryName: "France")
        #expect(beinFR.region == .fr)
        #expect(beinFR.canonicalNetworkID != nil)
        #expect(beinFR.canonicalNetworkID == beinFRExpected.canonicalNetworkID)

        let btSport1 = ChannelNormalizer.normalize(name: "UK-BT Sport 1", categoryName: "UK")
        #expect(btSport1.region == .uk)
        #expect(btSport1.canonicalNetworkID == "tnt_sports_1_uk")

        let daznES = ChannelNormalizer.normalize(name: "ESP- Dazn 1", categoryName: "Spain")
        let daznESExpected = ChannelNormalizer.normalize(name: "ES | DAZN 1", categoryName: "Spain")
        #expect(daznES.region == .es)
        #expect(daznES.canonicalNetworkID != nil)
        #expect(daznES.canonicalNetworkID == daznESExpected.canonicalNetworkID)

        let daznF1 = ChannelNormalizer.normalize(name: "ESP-Dazn Formula1", categoryName: "Spain")
        let daznF1Expected = ChannelNormalizer.normalize(name: "ES | DAZN F1", categoryName: "Spain")
        #expect(daznF1.region == .es)
        #expect(daznF1.canonicalNetworkID != nil)
        #expect(daznF1.canonicalNetworkID == daznF1Expected.canonicalNetworkID)

        let vamos = ChannelNormalizer.normalize(name: "ESP-#Vamos", categoryName: "Spain")
        #expect(vamos.region == .es)
        #expect(vamos.canonicalNetworkID != nil)

        let espn2 = ChannelNormalizer.normalize(name: "USA-ESPN-2", categoryName: "USA")
        #expect(espn2.region == .us)
        #expect(espn2.canonicalNetworkID == "espn2_us")

        let fs1 = ChannelNormalizer.normalize(name: "USA-Fox-Sports-1", categoryName: "USA")
        let fs1Expected = ChannelNormalizer.normalize(name: "US | FS1", categoryName: "USA")
        #expect(fs1.region == .us)
        #expect(fs1.canonicalNetworkID != nil)
        #expect(fs1.canonicalNetworkID == fs1Expected.canonicalNetworkID)
    }

    @Test("Detects plain target-country categories while filtering VOD, kids, and 24/7 categories")
    func detectsTargetCountryCategories() {
        for category in ["USA", "UK", "Canada", "Spain", "Portugal", "Germany", "France", "French-HD"] {
            #expect(
                SportsCategoryDetector.isSportsOrTargetBroadcastCategory(category),
                "Expected target country category '\(category)' to be accepted"
            )
        }

        for rejected in ["VOD Movies", "Kids", "US Kids & Family", "Spain 24/7 Series"] {
            #expect(
                !SportsCategoryDetector.isSportsOrTargetBroadcastCategory(rejected),
                "Expected non-live category '\(rejected)' to be rejected"
            )
        }
    }

    @Test("Identifies adult categories and channels without false positives on plus brands")
    func detectsAdultContentSafely() {
        for adult in ["Adult", "XXX", "For Adults", "FR | Adulte", "ES: Adultos +18", "18+ VIP"] {
            #expect(
                SportsCategoryDetector.isAdultCategory(adult),
                "Expected '\(adult)' to be flagged as adult"
            )
            #expect(!SportsCategoryDetector.isSportsOrTargetBroadcastCategory(adult))
        }

        for safe in ["USA", "UK Sports", "Portugal", "Canal+ Foot", "ESPN+", "TSN 1", "VOD Movies"] {
            #expect(
                !SportsCategoryDetector.isAdultCategory(safe),
                "Expected '\(safe)' not to be flagged as adult"
            )
        }
    }

    @Test("Installs supplemental remote aliases without overriding built-in mappings")
    func installsRemoteAliasesSafely() {
        defer { NetworkAliasRegistry.clearRemoteAliases() }

        NetworkAliasRegistry.installRemoteAliases([
            HeyWhatsOnChannelAliasDTO(
                alias: "US | Custom Arena Feed HD",
                normalizedAlias: "custom arena feed",
                country: "US",
                targetXmltvId: "US:CustomArena.us",
                targetName: "Custom Arena",
                canonicalNetworkId: "custom_arena_us",
                isSports: true
            ),
            HeyWhatsOnChannelAliasDTO(
                alias: "USA-ESPN",
                normalizedAlias: "espn",
                country: "US",
                targetXmltvId: "US:Wrong.us",
                targetName: "Wrong",
                canonicalNetworkId: "wrong_espn_override",
                isSports: true
            )
        ])

        let custom = ChannelNormalizer.normalize(name: "USA-Custom Arena Feed FHD", categoryName: "USA")
        #expect(custom.region == .us)
        #expect(custom.canonicalNetworkID == "custom_arena_us")

        let espn = ChannelNormalizer.normalize(name: "USA-ESPN", categoryName: "USA")
        #expect(espn.canonicalNetworkID == "espn_us")
    }

    @Test("Stores and resolves targetXmltvId from remote aliases including non-sports channels")
    func storesRemoteXMLTVAliases() {
        defer { NetworkAliasRegistry.clearRemoteAliases() }

        NetworkAliasRegistry.installRemoteAliases([
            HeyWhatsOnChannelAliasDTO(
                alias: "Canada- CBC Toronto HD",
                normalizedAlias: "cbc toronto",
                country: "CA",
                targetXmltvId: "CA:CBLTDT.ca",
                targetName: "CBC (CBLT) Toronto, ON",
                canonicalNetworkId: nil,
                isSports: false
            ),
            HeyWhatsOnChannelAliasDTO(
                alias: "FR-13eme_Rue",
                normalizedAlias: "13eme rue",
                country: "FR",
                targetXmltvId: "FR:13emeRue.fr",
                targetName: "13ème rue",
                canonicalNetworkId: nil,
                isSports: false
            ),
            HeyWhatsOnChannelAliasDTO(
                alias: "UK-BBC 1",
                normalizedAlias: "bbc 1",
                country: "UK",
                targetXmltvId: "UK:BBCOne.uk",
                targetName: "BBC One",
                canonicalNetworkId: "bbc_one_uk",
                isSports: false
            ),
            HeyWhatsOnChannelAliasDTO(
                alias: "FR-SP:Bein-Sports-1FR V2",
                normalizedAlias: "bein sports 1",
                country: "FR",
                targetXmltvId: "FR:beINSports1.fr",
                targetName: "beIN SPORTS 1",
                canonicalNetworkId: "bein_sports_1_fr",
                isSports: true
            )
        ])

        let cbc = ChannelNormalizer.normalize(name: "Canada- CBC Toronto HD", categoryName: "Canada")
        #expect(cbc.canonicalNetworkID == nil)
        #expect(NetworkAliasRegistry.resolveXMLTVChannelID(cleanedName: cbc.cleanedName, region: cbc.region) == "cbltdt.ca")

        let rue = ChannelNormalizer.normalize(name: "FR-13eme_Rue", categoryName: "French-HD")
        #expect(NetworkAliasRegistry.resolveXMLTVChannelID(cleanedName: rue.cleanedName, region: rue.region) == "13emerue.fr")

        let bbc1 = ChannelNormalizer.normalize(name: "UK-BBC 1", categoryName: "UK")
        #expect(NetworkAliasRegistry.resolveXMLTVChannelID(cleanedName: bbc1.cleanedName, region: bbc1.region) == "bbcone.uk")
        #expect(NetworkAliasRegistry.resolveXMLTVChannelID(cleanedName: "BBC One", region: .uk) == "bbcone.uk")

        let bein1 = ChannelNormalizer.normalize(name: "FR-SP:Bein-Sports-1FR V2", categoryName: "French Sports")
        #expect(NetworkAliasRegistry.resolveXMLTVChannelID(cleanedName: bein1.cleanedName, region: bein1.region) == "beinsports1.fr")
    }
}
