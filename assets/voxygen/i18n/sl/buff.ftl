buff-heal = Zdravljenje
    .desc = Skozi čas ti zaceli rane.
    .stat =
        { $duration ->
            [one] Povrne { $str_total } življenjskih točk v { $duration } sekundi.
           *[other] Povrne { $str_total } življenjskih točk v { $duration } sekundah.
        }
buff-potion = Napoj
    .desc = Na dušek ga izpij ...
buff-agility = Okretnost
    .desc =
        Lahko se premikaš hitreje,
        vendar utrpiš več škode in je zadaš manj.
    .stat =
        { $duration ->
            [one]
                Poveča hitrost premikanja za { $strength } %.
                Po drugi strani znatno opešajo tvoji napadi in obramba.
                Traja { $duration } sekundo.
            [two]
                Poveča hitrost premikanja za { $strength } %.
                Po drugi strani znatno opešajo tvoji napadi in obramba.
                Traja { $duration } sekundi.
            [few]
                Poveča hitrost premikanja za { $strength } %.
                Po drugi strani znatno opešajo tvoji napadi in obramba.
                Traja { $duration } sekunde.
           *[other]
                Poveča hitrost premikanja za { $strength } %.
                Po drugi strani znatno opešajo tvoji napadi in obramba.
                Traja { $duration } sekund.
        }
buff-saturation = Nasičenje
    .desc = Prek živil se ti skozi čas krepi zdravje.
buff-resting_heal = Zdravilni počitek
    .desc = Počitek te vsako sekundo pozdravi za { $rate } % ŽT.
buff-energy_regen = Obnavljanje energije
    .desc = Hitrejše obnavljanje energije.
    .stat =
        { $duration ->
            [one] Obnovi { $str_total } energije v obdobju { $duration } sekunde.
           *[other] Obnovi { $str_total } energije v obdobju { $duration } sekund.
        }
buff-combo_generation = Tvorjenje komba
    .desc = Skozi čas tvori kombo.
    .stat =
        { $duration ->
            [1] Tvori { $str_total } kombo po { $duration } sekundi.
           *[other] Tvori { $str_total } kombo po { $duration } sekundah.
        }
buff-increase_max_health = Okrepi življenjsko moč
    .desc = Poveča se količina tvojih življenjskih točk.
    .stat =
        { $duration ->
            [1]
                Poveča maksimum življenja
                za { $strength }.
                Traja { $duration } sekundo.
            [2]
                Poveča maksimum življenja
                za { $strength }.
                Traja { $duration } sekundi.
            [few]
                Poveča maksimum življenja
                za { $strength }.
                Traja { $duration } sekunde.
           *[other]
                Poveča maksimum življenja
                za { $strength }.
                Traja { $duration } sekund.
        }
buff-increase_max_energy = Poveča energijsko zmožnost
    .desc = Tvoj zgornji prag energije se poveča.
    .stat =
        { $duration ->
            [1]
                Poveča energijski maksimum
                za { $strength }.
                Traja { $duration } sekundo.
            [2]
                Poveča energijski maksimum
                za { $strength }.
                Traja { $duration } sekundi.
            [few]
                Poveča energijski maksimum
                za { $strength }.
                Traja { $duration } sekunde.
           *[other]
                Poveča energijski maksimum
                za { $strength }.
                Traja { $duration } sekund.
        }
buff-invulnerability = Neranljivost
    .desc = Noben napad te ne poškoduje.
    .stat =
        { $duration ->
            [1]
                Podeli neranljivost.
                Traja { $duration } sekundo.
            [2]
                Podeli neranljivost.
                Traja { $duration } sekundi.
            [few]
                Podeli neranljivost.
                Traja { $duration } sekunde.
           *[other]
                Podeli neranljivost.
                Traja { $duration } sekund.
        }
buff-protectingward = Zaščita
    .desc = Skrivnostna sila te ščiti pred napadi.
buff-frenzied = Pobesnelost
    .desc = Postaneš nenavadno hiter in se ne zmeniš za blage poškodbe.
buff-hastened = Naglica
    .desc = Tvoje gibanje in napadi so hitrejši.
buff-bleed = Krvavitev
    .desc = Povzroči navadno škodo.
buff-cursed = Prekletstvo
    .desc = Trpiš za prekletstvom.
buff-burn = V zubljih
    .desc = Goriš pri živem telesu.
buff-crippled = Pohabljenost
    .desc = Tvoje gibanje je oteženo zaradi hudih poškodb nog.
buff-frozen = Premrzlost
    .desc = Tvoje gibanje in napadi se upočasnijo.
buff-wet = Mokrota
    .desc = Drsiš po tleh in se težko ustaviš.
buff-poisoned = Zastrupljenost
    .desc = Čutiš, kako te zapušča življenje ...
buff-ensnared = Ovitost
    .desc = Vitice se ovijajo okoli tvojih nog in ti otežujejo gibanje.
buff-fortitude = Odločnost
    .desc = Pri opotekanju bolje loviš ravnotežje, in ko utrpiš škodo, nasprotnike lažje spraviš iz ravnotežja.
buff-parried = Odbit napad
    .desc = Tvoj napad je bil blokiran in zdaj se počasneje spravljaš k sebi.
buff-potionsickness = Slabost po napoju
    .desc = Če v krajšem času spiješ več kot en napoj, ima vsak naslednji manj dobrodejen učinek.
    .stat =
        { $duration ->
            [1]
                Zmanjša dobrodejen učinek
                vseh naslednjih napojev za { $strength } %.
                Traja { $duration } sekundo.
            [2]
                Zmanjša dobrodejen učinek
                vseh naslednjih napojev za { $strength } %.
                Traja { $duration } sekundi.
            [few]
                Zmanjša dobrodejen učinek
                vseh naslednjih napojev za { $strength } %.
                Traja { $duration } sekunde.
           *[other]
                Zmanjša dobrodejen učinek
                vseh naslednjih napojev za { $strength } %.
                Traja { $duration } sekund.
        }
buff-reckless = Brezobzirnost
    .desc = Tvoji napadi so močnejši, tvoja obramba pa šibkejša.
buff-polymorphed = Preobrazba
    .desc = Tvoje telo spreminja obliko.
buff-frigid = Ledeno mrzlo
    .desc = Zmrzne prste na tvojih nogah.
buff-lifesteal = Kraja življenja
    .desc = Izpije življenje tvojih sovražnikov.
buff-salamanderaspect = Salamandrova podoba
    .desc = Ne more te zajeti ogenj in hitreje se premikaš po lavi.
buff-imminentcritical = Neizbežen silovit napad
    .desc = Tvoj naslednji napad bo z vso silo zadel sovražnika.
buff-fury = Ihta
    .desc = Z ihto tvoji udarci tvorijo večji kombo.
buff-sunderer = Razbijanje
    .desc = Tvoji napadi razbijejo obrambo tvojih nasprotnikov in ti vrnejo energijo.
buff-defiance = Kljubovalnost
    .desc = Preneseš lahko močnejše napade in z vsakim prejetim udarcem okrepiš kombo, vendar se tudi upočasniš.
buff-bloodfeast = Krvožrtje
    .desc = Obnavljaš si življenje z napadi na krvaveče nasprotnike.
buff-berserk = Podivjanost
    .desc = Popade te divji bes, zato so tvoji napadi močnejši in naglejši, tvoje gibanje pa hitrejše. A posledično je tvoja obramba slabša.
buff-heatstroke = Vročinska kap
    .desc = Zaradi izpostavljenosti vročini te je zadela vročinska kap. Tvoj energijski prihodek in hitrost gibanja sta nižja. Počasi, da se ohladiš.
buff-scornfultaunt = Prezirljivo zbadanje
    .desc = Norčuješ se iz svojih sovražnikov, kar utrdi tvojo odločnost in vzdržljivost. Toda tvoja smrt okrepi morilca.
buff-rooted = Pognane korenine
    .desc = Ujet_a si na mestu in se ne moreš premakniti.
buff-winded = Zadihanost
    .desc = Čisto si zasopel_a, zato si počasneje povrneš energijo in se težje giblješ.
buff-concussion = Pretres
    .desc = Utrpel_a si udarec v glavo, kar te pošteno zmede, zato ne moreš izvajati kompleksnejših napadov.
buff-staggered = Izguba ravnotežja
    .desc = Vrže te iz ravnotežja in si lažja tarča težkih napadov.
buff-tenacity = Žilavost
    .desc = Ne le da lahko odbiješ težke napade, še energijo ti prinesejo. Vendar pa se giblješ počasneje.
buff-resilience = Trdoživost
    .desc = Ko si žrtev napada, ki naj bi te oslabil, dobiš večjo odpornost na bodoče učinke, ki bi te onesposobili.
buff-stormchaser = Nevihtnik
    .desc = Uživaš v nasilju. Ko tvoje puščice zadenejo, se še hitreje giblješ in napadaš.
buff-eagleeye = Sokolje oko
    .desc = Jasno vidiš ranljive točke na svojih tarčah in si sposoben_a usmeriti svoje puščice v te točke.
buff-chilled = Premraženost
    .desc = Hud mraz te upočasni in te izpostavi močnim napadom.
buff-ardenthunt = Zagret lov
    .desc = Tvoja vnema povzroči, da so tvoje puščice bolj smrtonosne za določeno tarčo, vendar tudi manj nevarne za ostale tarče.
buff-ignitearrow = Goreča puščica
    .desc = Svojo puščico zažgeš, zato bo tarča, ki jo puščica zadene, začela goreti. V nekaterih primerih lahko puščica povzroči eksplozijo.
buff-freezearrow = Ledena puščica
    .desc = Svojo naslednjo puščico oviješ v hlad, zato bo tarča, ki jo puščica zadene, zmrznila. V nekaterih primerih lahko tarča eksplodira v oblak slane.
buff-drencharrow = Strupena puščica
    .desc = Svojo puščico pomočiš v strup, zato bo tarča, ki jo puščica zadene, zastrupljena. V nekaterih primerih lahko tarča eksplodira v oblak strupa.
buff-joltarrow = Naelektrena puščica
    .desc = Puščico nabiješ z električno energijo, zato bodo okoli tarče, ki jo puščica zadene, švignile električne strele. Če jo pravilno izstreliš, jo lahko nekatere tarče privlačijo.
buff-mysterious = Skrivnostni učinek
buff-remove = Klikni, da odstraniš
