import 'package:flutter/material.dart';

import '../engine/settings.dart';
import '../engine/types.dart';
import 'i18n.dart';
import 'themes.dart';

class Palette {
  static const oceanTop = Color(0xFF4A9BE0);
  static const oceanBottom = Color(0xFF2F78C4);
  static Color get sand => Themes.current.sand;
  static const panel = Color(0xFFF7F4EE);
  static const panelBorder = Color(0xFFD9D2C3);
  static const ink = Color(0xFF2B2B2B);
  static const inkSoft = Color(0xFF6B6B6B);
  static const token = Color(0xFFF6E7C1);
  static const tokenRed = Color(0xFFC62828);
  static const gold = Color(0xFFF2B630);
  static const devCard = Color(0xFF7B4FB0);
  static const accent = Color(0xFF2E7D32);

  /// Player colors: the first [freeColors] for everyone, the rest with
  /// Holmstead Plus. Games send colors as positions in this list.
  static const playerChoices = <Color>[
    Color(0xFFE0443E), // red
    Color(0xFF2F6FDE), // blue
    Color(0xFFF08C1A), // orange
    Color(0xFFF4F4F4), // white
    Color(0xFF3BA55C), // green
    Color(0xFF8E4EC6), // purple
    // Holmstead Plus.
    Color(0xFFEC5FA5), // pink
    Color(0xFF16B6B0), // teal
    Color(0xFFF2C230), // gold
    Color(0xFF8B5A2B), // brown
    Color(0xFF2B2B2B), // black
    Color(0xFF9BD53B), // lime
    Color(0xFF1E3A8A), // navy
    Color(0xFF55C7F0), // sky
    Color(0xFFB0124F), // crimson
    Color(0xFF6B7A2E), // olive
    Color(0xFFFF7B5C), // coral
    Color(0xFFB8A6F0), // lavender
    Color(0xFF9AA5B1), // silver
    Color(0xFF7A1F1F), // maroon
    Color(0xFF00A86B), // jade
    Color(0xFFFFB6C1), // rose
    Color(0xFF4B0082), // indigo
    Color(0xFFD2691E), // copper
  ];
  static const freeColors = 6;

  static Color terrain(Terrain t) => Themes.current.terrain[t] ?? _baseTerrain(t);

  static Color _baseTerrain(Terrain t) => switch (t) {
        Terrain.forest => const Color(0xFF2F7D3A),
        Terrain.hills => const Color(0xFFC75B32),
        Terrain.pasture => const Color(0xFF9CCB4A),
        Terrain.fields => const Color(0xFFEDC147),
        Terrain.mountains => const Color(0xFF8C95A6),
        Terrain.desert => const Color(0xFFE2CB91),
        Terrain.sea => const Color(0xFF3A86D1),
        Terrain.gold => const Color(0xFFE8B326),
        Terrain.lake => const Color(0xFF5DADE2),
        Terrain.swamp => const Color(0xFF6E7F4E),
        Terrain.oasis => const Color(0xFF4DB6AC),
      };

  static Color resource(Resource r) => switch (r) {
        Resource.wood => terrain(Terrain.forest),
        Resource.brick => terrain(Terrain.hills),
        Resource.sheep => terrain(Terrain.pasture),
        Resource.wheat => terrain(Terrain.fields),
        Resource.ore => terrain(Terrain.mountains),
        Resource.paper => const Color(0xFF7FB069),
        Resource.cloth => const Color(0xFFE6D06E),
        Resource.coin => const Color(0xFF5B7DB1),
      };

  /// Strongholds: the color of each improvement track.
  static Color track(Track t) => switch (t) {
        Track.trade => const Color(0xFFE2B714),
        Track.politics => const Color(0xFF3567C4),
        Track.science => const Color(0xFF3F9B4B),
      };

  static const barbarian = Color(0xFF5D4037);
  static const redDie = Color(0xFFD32F2F);
  static const yellowDie = Color(0xFFFBC02D);

  /// Text/icon color that reads on top of [c].
  static Color onColor(Color c) => c.computeLuminance() > 0.6 ? ink : Colors.white;

  /// A darker shade, used for outlines.
  static Color darker(Color c, [double amount = 0.35]) {
    final hsl = HSLColor.fromColor(c);
    return hsl.withLightness((hsl.lightness * (1 - amount)).clamp(0.0, 1.0)).toColor();
  }
}

class GameIcons {
  static IconData resource(Resource r) => switch (r) {
        Resource.wood => Icons.forest,
        Resource.brick => Icons.house_siding,
        Resource.sheep => Icons.cloud,
        Resource.wheat => Icons.grass,
        Resource.ore => Icons.terrain,
        Resource.paper => Icons.description,
        Resource.cloth => Icons.checkroom,
        Resource.coin => Icons.toll,
      };

  static IconData track(Track t) => switch (t) {
        Track.trade => Icons.storefront,
        Track.politics => Icons.account_balance,
        Track.science => Icons.science,
      };

  static IconData progress(ProgressCard c) => switch (c) {
        ProgressCard.alchemist => Icons.casino,
        ProgressCard.crane => Icons.construction,
        ProgressCard.engineer => Icons.fort,
        ProgressCard.inventor => Icons.swap_calls,
        ProgressCard.irrigation => Icons.water_drop,
        ProgressCard.medicine => Icons.healing,
        ProgressCard.mining => Icons.hardware,
        ProgressCard.printer => Icons.print,
        ProgressCard.roadBuilding => Icons.add_road,
        ProgressCard.smith => Icons.handyman,
        ProgressCard.commercialHarbor => Icons.anchor,
        ProgressCard.masterMerchant => Icons.visibility,
        ProgressCard.merchant => Icons.person_pin_circle,
        ProgressCard.merchantFleet => Icons.directions_boat,
        ProgressCard.resourceMonopoly => Icons.inventory_2,
        ProgressCard.tradeMonopoly => Icons.paid,
        ProgressCard.bishop => Icons.church,
        ProgressCard.constitution => Icons.gavel,
        ProgressCard.deserter => Icons.directions_run,
        ProgressCard.diplomat => Icons.handshake,
        ProgressCard.intrigue => Icons.theater_comedy,
        ProgressCard.saboteur => Icons.local_fire_department,
        ProgressCard.spy => Icons.person_search,
        ProgressCard.warlord => Icons.campaign,
        ProgressCard.wedding => Icons.favorite,
      };

  static const barbarianShip = Icons.sailing;
  static const wall = Icons.fort;
  static const improve = Icons.location_city;

  static IconData terrain(Terrain t) => switch (t) {
        Terrain.desert => Icons.wb_sunny_outlined,
        Terrain.sea => Icons.waves,
        Terrain.gold => Icons.diamond,
        Terrain.lake => Icons.phishing,
        Terrain.swamp => Icons.grass,
        Terrain.oasis => Icons.water_drop,
        _ => resource(t.resource!),
      };

  static IconData devCard(DevCard c) => switch (c) {
        DevCard.knight => Icons.shield,
        DevCard.victoryPoint => Icons.star,
        DevCard.roadBuilding => Icons.add_road,
        DevCard.yearOfPlenty => Icons.card_giftcard,
        DevCard.monopoly => Icons.attach_money,
      };

  static const cards = Icons.style;
  static const dev = Icons.auto_awesome;
  static const knight = Icons.shield;
  static const road = Icons.route;
  static const ship = Icons.sailing;
  static const moveShip = Icons.open_with;
}

String resourceName(Resource r) => switch (r) {
      Resource.wood => tr('Lumber', 'Skog'),
      Resource.brick => tr('Brick', 'Murstein'),
      Resource.sheep => tr('Wool', 'Sau'),
      Resource.wheat => tr('Grain', 'Strå'),
      Resource.ore => tr('Ore', 'Malm'),
      Resource.paper => tr('Paper', 'Papir'),
      Resource.cloth => tr('Cloth', 'Tøy'),
      Resource.coin => tr('Coin', 'Mynt'),
    };

String scenarioName(Scenario s) => switch (s) {
      Scenario.none => tr('No scenario', 'Ingen scenario'),
      Scenario.fishermen => tr('Fishing Grounds', 'Fiskeplassene'),
      Scenario.rivers => tr('Gold Rivers', 'Gullelvene'),
      Scenario.caravans => tr('Camel Trails', 'Kamelstiene'),
      Scenario.barbarians => tr('Coastal Raids', 'Kystangrep'),
      Scenario.explorers => tr('Into the Fog', 'Inn i tåken'),
    };

String scenarioHelp(Scenario s) => switch (s) {
      Scenario.none => tr('Play the island as it is.', 'Spill på øya slik den er.'),
      Scenario.fishermen => tr('A lake replaces the desert and fishing grounds ring the coast. Towns next to them catch fish, which buy favours: 2 chase the robber away, 3 steal a card, 4 take a resource, 5 build a road, 7 draw a development card. Whoever fishes up the old boot needs a point more to win.', 'En innsjø erstatter ørkenen, og fiskeplasser ligger rundt kysten. Hus ved dem fanger fisk, som kan byttes mot hjelp: 2 jager røveren bort, 3 stjeler et kort, 4 gir en råvare, 5 bygger en vei, 7 gir et utviklingskort. Den som fisker opp den gamle støvelen, trenger ett poeng ekstra for å vinne.'),
      Scenario.rivers => tr('Two rivers cross the island. A house or road beside a river earns 1 gold coin, a bridge across one (2 brick, 1 wood) earns 3. Spend 2 coins for any resource, twice a turn. The richest player gets 1 point; everyone tied for the fewest coins loses 2.', 'To elver renner over øya. Et hus eller en vei ved en elv gir 1 gullmynt, en bro over (2 murstein, 1 skog) gir 3. Bruk 2 mynter på en valgfri råvare, to ganger per tur. Den rikeste får 1 poeng; alle som har færrest mynter mister 2.'),
      Scenario.caravans => tr('Three camel caravans leave the oasis in the middle. After every turn with a new house or city, everyone bids wool and grain on where the next camel goes. A road beside a camel counts double for Great Road, and a house or city between two camels is worth 1 point. Play to 12.', 'Tre kamelkaravaner drar ut fra oasen i midten. Etter hver tur med et nytt hus eller en ny by byr alle ull og korn på hvor neste kamel skal. En vei ved en kamel teller dobbelt for Storveien, og et hus eller en by mellom to kameler er verdt 1 poeng. Spill til 12.'),
      Scenario.barbarians => tr('After every roll, a barbarian lands on each coastal tile with that number, and a tile with barbarians produces nothing (3 at most). Hire knights (1 wool, 1 grain, 1 ore) onto your roads: when the knights around a tile outnumber its barbarians, they are taken prisoner. Every 2 prisoners score 1 point.', 'Etter hvert kast går en barbar i land på hver kystrute med det tallet, og en rute med barbarer gir ingenting (høyst 3). Lei riddere (1 ull, 1 korn, 1 malm) til veiene dine: når ridderne rundt en rute er flere enn barbarene, blir de tatt til fange. Hver 2. fange gir 1 poeng.'),
      Scenario.explorers => tr('Played on the Island Hopping board. Beyond the home island the sea lies in fog. Ships and roads reveal the tiles around them, and discovering land gives you one of its resources. Pirate lairs hide in the fog: a ship beside one can attack it with a crew (1 wool, 1 ore), once a turn. The attack that breaks it (strength 3) captures it for 2 points.', 'Spilles på Øyhopping-brettet. Utenfor hjemøya ligger havet i tåke. Skip og veier avslører rutene rundt seg, og når du oppdager land får du en av råvarene der. Piratreder skjuler seg i tåken: et skip ved siden av kan angripe med et mannskap (1 ull, 1 malm), én gang per tur. Angrepet som knekker redet (styrke 3) tar det, og gir 2 poeng.'),
    };

String trackName(Track t) => switch (t) {
      Track.trade => tr('Trade', 'Handel'),
      Track.politics => tr('Politics', 'Politikk'),
      Track.science => tr('Science', 'Vitenskap'),
    };

/// What each improvement level is called, and what level 3 unlocks.
String improvementName(Track t, int level) => switch (t) {
      Track.trade => ['', tr('Market', 'Marked'), tr('Trading House', 'Handelshus'), tr('Merchant Guild', 'Handelslaug'), tr('Bank', 'Bank'), tr('Great Exchange', 'Storbørs')][level],
      Track.politics => ['', tr('Town Hall', 'Rådhus'), tr('Church', 'Kirke'), tr('Fortress', 'Festning'), tr('Cathedral', 'Katedral'), tr('High Assembly', 'Riksforsamling')][level],
      Track.science => ['', tr('Abbey', 'Kloster'), tr('Library', 'Bibliotek'), tr('Aqueduct', 'Akvedukt'), tr('Theater', 'Teater'), tr('University', 'Universitet')][level],
    };

String trackPerk(Track t) => switch (t) {
      Track.trade => tr('Level 3: trade commodities 2:1 with the bank.', 'Nivå 3: bytt handelsvarer 2:1 med banken.'),
      Track.politics => tr('Level 3: promote knights to mighty.', 'Nivå 3: gjør riddere mektige.'),
      Track.science => tr('Level 3: when a roll gives you nothing, take any resource.', 'Nivå 3: når et kast ikke gir deg noe, ta en valgfri råvare.'),
    };

String progressName(ProgressCard c) => switch (c) {
      ProgressCard.alchemist => tr('Fortune Teller', 'Spåkone'),
      ProgressCard.crane => tr('Crane', 'Kran'),
      ProgressCard.engineer => tr('Engineer', 'Ingeniør'),
      ProgressCard.inventor => tr('Inventor', 'Oppfinner'),
      ProgressCard.irrigation => tr('Irrigation', 'Vanning'),
      ProgressCard.medicine => tr('Medicine', 'Medisin'),
      ProgressCard.mining => tr('Mining', 'Gruvedrift'),
      ProgressCard.printer => tr('Library', 'Bibliotek'),
      ProgressCard.roadBuilding => tr('Road Crew', 'Veilag'),
      ProgressCard.smith => tr('Smith', 'Smed'),
      ProgressCard.commercialHarbor => tr('Harbor Deal', 'Havneavtale'),
      ProgressCard.masterMerchant => tr('Trade Baron', 'Handelsbaron'),
      ProgressCard.merchant => tr('Merchant', 'Kjøpmann'),
      ProgressCard.merchantFleet => tr('Cargo Fleet', 'Lasteflåte'),
      ProgressCard.resourceMonopoly => tr('Requisition', 'Rekvirering'),
      ProgressCard.tradeMonopoly => tr('Market Squeeze', 'Markedspress'),
      ProgressCard.bishop => tr('Tax Collector', 'Skatteoppkrever'),
      ProgressCard.constitution => tr('Charter', 'Charter'),
      ProgressCard.deserter => tr('Turncoat', 'Overløper'),
      ProgressCard.diplomat => tr('Diplomat', 'Diplomat'),
      ProgressCard.intrigue => tr('Intrigue', 'Intrige'),
      ProgressCard.saboteur => tr('Saboteur', 'Sabotør'),
      ProgressCard.spy => tr('Spy', 'Spion'),
      ProgressCard.warlord => tr('Rally', 'Mobilisering'),
      ProgressCard.wedding => tr('Feast', 'Festmåltid'),
    };

String progressHelp(ProgressCard c) => switch (c) {
      ProgressCard.alchemist => tr('Before rolling: choose what the red and yellow dice show.', 'Før du kaster: velg hva den røde og den gule terningen viser.'),
      ProgressCard.crane => tr('Your next city improvement this turn costs 1 commodity less.', 'Neste byforbedring denne turen koster 1 handelsvare mindre.'),
      ProgressCard.engineer => tr('Build a city wall for free.', 'Bygg en bymur gratis.'),
      ProgressCard.inventor => tr('Swap two number tokens (not 2, 12, 6 or 8).', 'Bytt plass på to tallbrikker (ikke 2, 12, 6 eller 8).'),
      ProgressCard.irrigation => tr('Take 2 grain for each fields tile next to your towns.', 'Ta 2 strå for hver åker ved husene dine.'),
      ProgressCard.medicine => tr('Upgrade a settlement to a city for 2 ore and 1 grain.', 'Gjør et hus om til by for 2 malm og 1 strå.'),
      ProgressCard.mining => tr('Take 2 ore for each mountains tile next to your towns.', 'Ta 2 malm for hvert fjell ved husene dine.'),
      ProgressCard.printer => tr('1 victory point.', '1 seierspoeng.'),
      ProgressCard.roadBuilding => tr('Build 2 roads for free.', 'Bygg 2 veier gratis.'),
      ProgressCard.smith => tr('Promote up to 2 knights for free.', 'Forfrem opptil 2 riddere gratis.'),
      ProgressCard.commercialHarbor => tr('Give each player a resource; each gives you a commodity back.', 'Gi hver spiller en råvare; hver gir deg en handelsvare tilbake.'),
      ProgressCard.masterMerchant => tr('Look at the hand of a player with more points and take 2 cards.', 'Se på hånden til en spiller med flere poeng og ta 2 kort.'),
      ProgressCard.merchant => tr('Place the merchant by your town: 2:1 for that tile, and 1 point while you have it.', 'Sett kjøpmannen ved byen din: 2:1 for den ruten, og 1 poeng så lenge du har den.'),
      ProgressCard.merchantFleet => tr('Trade one kind of card 2:1 with the bank this turn.', 'Bytt én slags kort 2:1 med banken denne turen.'),
      ProgressCard.resourceMonopoly => tr('Name a resource: every player gives you 2 of it.', 'Velg en råvare: alle spillere gir deg 2 av den.'),
      ProgressCard.tradeMonopoly => tr('Name a commodity: every player gives you 1 of it.', 'Velg en handelsvare: alle spillere gir deg 1 av den.'),
      ProgressCard.bishop => tr('Move the robber and steal a card from everyone next to it.', 'Flytt røveren og stjel et kort fra alle ved siden av den.'),
      ProgressCard.constitution => tr('1 victory point.', '1 seierspoeng.'),
      ProgressCard.deserter => tr("A player removes one of their knights; you place one of yours just as strong.", "En spiller fjerner en av ridderne sine; du setter ut en av dine som er like sterk."),
      ProgressCard.diplomat => tr('Remove a road with a loose end. If it is yours, build it again elsewhere.', 'Fjern en vei med en løs ende. Er den din, bygg den et annet sted.'),
      ProgressCard.intrigue => tr('Chase off another knight that stands on your road.', 'Jag bort en annen ridder som står på veien din.'),
      ProgressCard.saboteur => tr('Everyone with as many points as you or more discards half their cards.', 'Alle med like mange poeng som deg eller flere kaster halvparten av kortene sine.'),
      ProgressCard.spy => tr("Look at a player's progress cards and take one.", "Se på fremskrittskortene til en spiller og ta ett."),
      ProgressCard.warlord => tr('Activate all your knights for free.', 'Aktiver alle ridderne dine gratis.'),
      ProgressCard.wedding => tr('Everyone with more points than you gives you 2 cards of their choice.', 'Alle med flere poeng enn deg gir deg 2 kort de velger selv.'),
    };

String devCardName(DevCard c) => switch (c) {
      DevCard.knight => tr('Soldier', 'Soldat'),
      DevCard.victoryPoint => tr('Monument', 'Monument'),
      DevCard.roadBuilding => tr('Road Crew', 'Veilag'),
      DevCard.yearOfPlenty => tr('Bountiful Harvest', 'Rik høst'),
      DevCard.monopoly => tr('Hoard', 'Hamstring'),
    };

String devCardHelp(DevCard c) => switch (c) {
      DevCard.knight => tr('Move the robber and steal a card.', 'Flytt røveren og stjel et kort.'),
      DevCard.victoryPoint => tr('Worth 1 victory point. Kept hidden.', 'Gir 1 seierspoeng. Holdes hemmelig.'),
      DevCard.roadBuilding => tr('Build 2 roads for free.', 'Bygg 2 veier gratis.'),
      DevCard.yearOfPlenty => tr('Take any 2 resources from the bank.', 'Ta 2 valgfrie råvarer fra banken.'),
      DevCard.monopoly => tr('Take all of one resource from every player.', 'Ta alt av én råvare fra alle spillere.'),
    };

/// A piece, with its article, for sentences like "built a road".
String pieceName(PieceKind k) => switch (k) {
      PieceKind.road => tr('a road', 'en vei'),
      PieceKind.settlement => tr('a settlement', 'et hus'),
      PieceKind.city => tr('a city', 'en by'),
      PieceKind.ship => tr('a ship', 'et skip'),
      PieceKind.knight => tr('a knight', 'en ridder'),
      PieceKind.cityWall => tr('a city wall', 'en bymur'),
    };
