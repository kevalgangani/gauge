import Foundation

/// The lines of macOS 27's `zone.tab` for nine countries with several times, and their offsets
/// in minutes in January and July 2026. A copy, so that an update of macOS changes no result.
enum ZoneTabFixture {
    static let tab = """
        AU	-3133+15905	Australia/Lord_Howe	Lord Howe Island
        AU	-5430+15857	Antarctica/Macquarie	Macquarie Island
        AU	-4253+14719	Australia/Hobart	Tasmania
        AU	-3749+14458	Australia/Melbourne	Victoria
        AU	-3352+15113	Australia/Sydney	New South Wales (most areas)
        AU	-3157+14127	Australia/Broken_Hill	New South Wales (Yancowinna)
        AU	-2728+15302	Australia/Brisbane	Queensland (most areas)
        AU	-2016+14900	Australia/Lindeman	Queensland (Whitsunday Islands)
        AU	-3455+13835	Australia/Adelaide	South Australia
        AU	-1228+13050	Australia/Darwin	Northern Territory
        AU	-3157+11551	Australia/Perth	Western Australia (most areas)
        AU	-3143+12852	Australia/Eucla	Western Australia (Eucla)
        BR	-0351-03225	America/Noronha	Atlantic islands
        BR	-0127-04829	America/Belem	Para (east), Amapa
        BR	-0343-03830	America/Fortaleza	Brazil (northeast: MA, PI, CE, RN, PB)
        BR	-0803-03454	America/Recife	Pernambuco
        BR	-0712-04812	America/Araguaina	Tocantins
        BR	-0940-03543	America/Maceio	Alagoas, Sergipe
        BR	-1259-03831	America/Bahia	Bahia
        BR	-2332-04637	America/Sao_Paulo	Brazil (southeast: GO, DF, MG, ES, RJ, SP, PR, SC, RS)
        BR	-2027-05437	America/Campo_Grande	Mato Grosso do Sul
        BR	-1535-05605	America/Cuiaba	Mato Grosso
        BR	-0226-05452	America/Santarem	Para (west)
        BR	-0846-06354	America/Porto_Velho	Rondonia
        BR	+0249-06040	America/Boa_Vista	Roraima
        BR	-0308-06001	America/Manaus	Amazonas (east)
        BR	-0640-06952	America/Eirunepe	Amazonas (west)
        BR	-0958-06748	America/Rio_Branco	Acre
        CA	+4734-05243	America/St_Johns	Newfoundland, Labrador (SE)
        CA	+4439-06336	America/Halifax	Atlantic - NS (most areas), PE
        CA	+4612-05957	America/Glace_Bay	Atlantic - NS (Cape Breton)
        CA	+4606-06447	America/Moncton	Atlantic - New Brunswick
        CA	+5320-06025	America/Goose_Bay	Atlantic - Labrador (most areas)
        CA	+5125-05707	America/Blanc-Sablon	AST - QC (Lower North Shore)
        CA	+4339-07923	America/Toronto	Eastern - ON & QC (most areas)
        CA	+6344-06828	America/Iqaluit	Eastern - NU (most areas)
        CA	+484531-0913718	America/Atikokan	EST - ON (Atikokan), NU (Coral H)
        CA	+4953-09709	America/Winnipeg	EST - Manitoba, ON (northwest)
        CA	+744144-0944945	America/Resolute	Central - NU (Resolute)
        CA	+624900-0920459	America/Rankin_Inlet	Central - NU (central)
        CA	+5024-10439	America/Regina	CST - SK (most areas)
        CA	+5017-10750	America/Swift_Current	CST - SK (midwest)
        CA	+5333-11328	America/Edmonton	CST - AB, BC(E), NT(E), SK(W)
        CA	+690650-1050310	America/Cambridge_Bay	Mountain - NU (west)
        CA	+682059-1334300	America/Inuvik	CST - NT (west)
        CA	+4916-12307	America/Vancouver	MST - BC (most areas)
        CA	+4906-11631	America/Creston	MST - BC (Creston)
        CA	+5546-12014	America/Dawson_Creek	MST - BC (Dawson Cr, Ft St John)
        CA	+5848-12242	America/Fort_Nelson	MST - BC (Ft Nelson)
        CA	+6043-13503	America/Whitehorse	MST - Yukon (east)
        CA	+6404-13925	America/Dawson	MST - Yukon (west)
        ES	+4024-00341	Europe/Madrid	Spain (mainland)
        ES	+3553-00519	Africa/Ceuta	Ceuta, Melilla
        ES	+2806-01524	Atlantic/Canary	Canary Islands
        ID	-0610+10648	Asia/Jakarta	Java, Sumatra
        ID	-0002+10920	Asia/Pontianak	Borneo (west, central)
        ID	-0507+11924	Asia/Makassar	Borneo (east, south), Sulawesi/Celebes, Bali, Nusa Tengarra, Timor (west)
        ID	-0232+14042	Asia/Jayapura	New Guinea (West Papua / Irian Jaya), Malukus/Moluccas
        MX	+1924-09909	America/Mexico_City	Central Mexico
        MX	+2105-08646	America/Cancun	Quintana Roo
        MX	+2058-08937	America/Merida	Campeche, Yucatan
        MX	+2540-10019	America/Monterrey	Durango; Coahuila, Nuevo Leon, Tamaulipas (most areas)
        MX	+2550-09730	America/Matamoros	Coahuila, Nuevo Leon, Tamaulipas (US border)
        MX	+2838-10605	America/Chihuahua	Chihuahua (most areas)
        MX	+3144-10629	America/Ciudad_Juarez	Chihuahua (US border - west)
        MX	+2934-10425	America/Ojinaga	Chihuahua (US border - east)
        MX	+2313-10625	America/Mazatlan	Baja California Sur, Nayarit (most areas), Sinaloa
        MX	+2048-10515	America/Bahia_Banderas	Bahia de Banderas
        MX	+2904-11058	America/Hermosillo	Sonora
        MX	+3232-11701	America/Tijuana	Baja California
        RU	+5443+02030	Europe/Kaliningrad	MSK-01 - Kaliningrad
        RU	+554521+0373704	Europe/Moscow	MSK+00 - Moscow area
        RU	+5836+04939	Europe/Kirov	MSK+00 - Kirov
        RU	+4844+04425	Europe/Volgograd	MSK+00 - Volgograd
        RU	+4621+04803	Europe/Astrakhan	MSK+01 - Astrakhan
        RU	+5134+04602	Europe/Saratov	MSK+01 - Saratov
        RU	+5420+04824	Europe/Ulyanovsk	MSK+01 - Ulyanovsk
        RU	+5312+05009	Europe/Samara	MSK+01 - Samara, Udmurtia
        RU	+5651+06036	Asia/Yekaterinburg	MSK+02 - Urals
        RU	+5500+07324	Asia/Omsk	MSK+03 - Omsk
        RU	+5502+08255	Asia/Novosibirsk	MSK+04 - Novosibirsk
        RU	+5322+08345	Asia/Barnaul	MSK+04 - Altai
        RU	+5630+08458	Asia/Tomsk	MSK+04 - Tomsk
        RU	+5345+08707	Asia/Novokuznetsk	MSK+04 - Kemerovo
        RU	+5601+09250	Asia/Krasnoyarsk	MSK+04 - Krasnoyarsk area
        RU	+5216+10420	Asia/Irkutsk	MSK+05 - Irkutsk, Buryatia
        RU	+5203+11328	Asia/Chita	MSK+06 - Zabaykalsky
        RU	+6200+12940	Asia/Yakutsk	MSK+06 - Lena River
        RU	+623923+1353314	Asia/Khandyga	MSK+06 - Tomponsky, Ust-Maysky
        RU	+4310+13156	Asia/Vladivostok	MSK+07 - Amur River
        RU	+643337+1431336	Asia/Ust-Nera	MSK+07 - Oymyakonsky
        RU	+5934+15048	Asia/Magadan	MSK+08 - Magadan
        RU	+4658+14242	Asia/Sakhalin	MSK+08 - Sakhalin Island
        RU	+6728+15343	Asia/Srednekolymsk	MSK+08 - Sakha (E), N Kuril Is
        RU	+5301+15839	Asia/Kamchatka	MSK+09 - Kamchatka
        RU	+6445+17729	Asia/Anadyr	MSK+09 - Bering Sea
        NZ	-3652+17446	Pacific/Auckland	most of New Zealand
        NZ	-4357-17633	Pacific/Chatham	Chatham Islands
        US	+404251-0740023	America/New_York	Eastern (most areas)
        US	+421953-0830245	America/Detroit	Eastern - MI (most areas)
        US	+381515-0854534	America/Kentucky/Louisville	Eastern - KY (Louisville area)
        US	+364947-0845057	America/Kentucky/Monticello	Eastern - KY (Wayne)
        US	+394606-0860929	America/Indiana/Indianapolis	Eastern - IN (most areas)
        US	+384038-0873143	America/Indiana/Vincennes	Eastern - IN (Da, Du, K, Mn)
        US	+410305-0863611	America/Indiana/Winamac	Eastern - IN (Pulaski)
        US	+382232-0862041	America/Indiana/Marengo	Eastern - IN (Crawford)
        US	+382931-0871643	America/Indiana/Petersburg	Eastern - IN (Pike)
        US	+384452-0850402	America/Indiana/Vevay	Eastern - IN (Switzerland)
        US	+415100-0873900	America/Chicago	Central (most areas)
        US	+375711-0864541	America/Indiana/Tell_City	Central - IN (Perry)
        US	+411745-0863730	America/Indiana/Knox	Central - IN (Starke)
        US	+450628-0873651	America/Menominee	Central - MI (Wisconsin border)
        US	+470659-1011757	America/North_Dakota/Center	Central - ND (Oliver)
        US	+465042-1012439	America/North_Dakota/New_Salem	Central - ND (Morton rural)
        US	+471551-1014640	America/North_Dakota/Beulah	Central - ND (Mercer)
        US	+394421-1045903	America/Denver	Mountain (most areas)
        US	+433649-1161209	America/Boise	Mountain - ID (south), OR (east)
        US	+332654-1120424	America/Phoenix	MST - AZ (except Navajo)
        US	+340308-1181434	America/Los_Angeles	Pacific
        US	+611305-1495401	America/Anchorage	Alaska (most areas)
        US	+581807-1342511	America/Juneau	Alaska - Juneau area
        US	+571035-1351807	America/Sitka	Alaska - Sitka area
        US	+550737-1313435	America/Metlakatla	Alaska - Annette Island
        US	+593249-1394338	America/Yakutat	Alaska - Yakutat
        US	+643004-1652423	America/Nome	Alaska (west)
        US	+515248-1763929	America/Adak	Alaska - western Aleutians
        US	+211825-1575130	Pacific/Honolulu	Hawaii
        """
}

extension ZoneTabFixture {
    private static let listed = """
        Australia/Lord_Howe 660 630
        Antarctica/Macquarie 660 600
        Australia/Hobart 660 600
        Australia/Melbourne 660 600
        Australia/Sydney 660 600
        Australia/Broken_Hill 630 570
        Australia/Brisbane 600 600
        Australia/Lindeman 600 600
        Australia/Adelaide 630 570
        Australia/Darwin 570 570
        Australia/Perth 480 480
        Australia/Eucla 525 525
        America/Noronha -120 -120
        America/Belem -180 -180
        America/Fortaleza -180 -180
        America/Recife -180 -180
        America/Araguaina -180 -180
        America/Maceio -180 -180
        America/Bahia -180 -180
        America/Sao_Paulo -180 -180
        America/Campo_Grande -240 -240
        America/Cuiaba -240 -240
        America/Santarem -180 -180
        America/Porto_Velho -240 -240
        America/Boa_Vista -240 -240
        America/Manaus -240 -240
        America/Eirunepe -300 -300
        America/Rio_Branco -300 -300
        America/St_Johns -210 -150
        America/Halifax -240 -180
        America/Glace_Bay -240 -180
        America/Moncton -240 -180
        America/Goose_Bay -240 -180
        America/Blanc-Sablon -240 -240
        America/Toronto -300 -240
        America/Iqaluit -300 -240
        America/Atikokan -300 -300
        America/Winnipeg -360 -300
        America/Resolute -360 -300
        America/Rankin_Inlet -360 -300
        America/Regina -360 -360
        America/Swift_Current -360 -360
        America/Edmonton -420 -360
        America/Cambridge_Bay -420 -360
        America/Inuvik -420 -360
        America/Vancouver -480 -420
        America/Creston -420 -420
        America/Dawson_Creek -420 -420
        America/Fort_Nelson -420 -420
        America/Whitehorse -420 -420
        America/Dawson -420 -420
        Europe/Madrid 60 120
        Africa/Ceuta 60 120
        Atlantic/Canary 0 60
        Asia/Jakarta 420 420
        Asia/Pontianak 420 420
        Asia/Makassar 480 480
        Asia/Jayapura 540 540
        America/Mexico_City -360 -360
        America/Cancun -300 -300
        America/Merida -360 -360
        America/Monterrey -360 -360
        America/Matamoros -360 -300
        America/Chihuahua -360 -360
        America/Ciudad_Juarez -420 -360
        America/Ojinaga -360 -300
        America/Mazatlan -420 -420
        America/Bahia_Banderas -360 -360
        America/Hermosillo -420 -420
        America/Tijuana -480 -420
        Europe/Kaliningrad 120 120
        Europe/Moscow 180 180
        Europe/Kirov 180 180
        Europe/Volgograd 180 180
        Europe/Astrakhan 240 240
        Europe/Saratov 240 240
        Europe/Ulyanovsk 240 240
        Europe/Samara 240 240
        Asia/Yekaterinburg 300 300
        Asia/Omsk 360 360
        Asia/Novosibirsk 420 420
        Asia/Barnaul 420 420
        Asia/Tomsk 420 420
        Asia/Novokuznetsk 420 420
        Asia/Krasnoyarsk 420 420
        Asia/Irkutsk 480 480
        Asia/Chita 540 540
        Asia/Yakutsk 540 540
        Asia/Khandyga 540 540
        Asia/Vladivostok 600 600
        Asia/Ust-Nera 600 600
        Asia/Magadan 660 660
        Asia/Sakhalin 660 660
        Asia/Srednekolymsk 660 660
        Asia/Kamchatka 720 720
        Asia/Anadyr 720 720
        Pacific/Auckland 780 720
        Pacific/Chatham 825 765
        America/New_York -300 -240
        America/Detroit -300 -240
        America/Kentucky/Louisville -300 -240
        America/Kentucky/Monticello -300 -240
        America/Indiana/Indianapolis -300 -240
        America/Indiana/Vincennes -300 -240
        America/Indiana/Winamac -300 -240
        America/Indiana/Marengo -300 -240
        America/Indiana/Petersburg -300 -240
        America/Indiana/Vevay -300 -240
        America/Chicago -360 -300
        America/Indiana/Tell_City -360 -300
        America/Indiana/Knox -360 -300
        America/Menominee -360 -300
        America/North_Dakota/Center -360 -300
        America/North_Dakota/New_Salem -360 -300
        America/North_Dakota/Beulah -360 -300
        America/Denver -420 -360
        America/Boise -420 -360
        America/Phoenix -420 -420
        America/Los_Angeles -480 -420
        America/Anchorage -540 -480
        America/Juneau -540 -480
        America/Sitka -540 -480
        America/Metlakatla -540 -480
        America/Yakutat -540 -480
        America/Nome -540 -480
        America/Adak -600 -540
        Pacific/Honolulu -600 -600
        """

    static let offsets: [String: [Int]] = Dictionary(
        uniqueKeysWithValues: listed.split(separator: "\n").map { line in
            let fields = line.split(separator: " ")
            return (String(fields[0]), fields.dropFirst().compactMap { Int($0).map { $0 * 60 } })
        })
}
