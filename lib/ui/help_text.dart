import 'package:flutter/material.dart';

/// One topic in "How to play": a heading and a few short paragraphs.
class HelpTopic {
  final IconData icon;
  final String title;
  final List<String> lines;
  const HelpTopic(this.icon, this.title, this.lines);
}

/// A chapter: the base game, one expansion, a scenario...
class HelpChapter {
  final String id;
  final IconData icon;
  final String title;
  final String intro;
  final List<HelpTopic> topics;
  const HelpChapter(this.id, this.icon, this.title, this.intro, this.topics);
}

enum HelpLanguage { english, norwegian }

/// Every chapter, in both languages, written so kids can follow.
List<HelpChapter> helpChapters(HelpLanguage lang) => lang == HelpLanguage.english ? _english : _norwegian;

// ---------------------------------------------------------------------------
// English

const _english = <HelpChapter>[
  HelpChapter('basics', Icons.hexagon, 'The basic game', 'Build towns on an island, collect cards and be the first to reach the winning points.', [
    HelpTopic(Icons.emoji_events, 'How do I win?', [
      'Be the first to get the number of points shown by the trophy (usually 10).',
      'A settlement is 1 point. A city is 2 points.',
      'Longest Road and Largest Army are 2 points each. Some development cards are 1 point.',
    ]),
    HelpTopic(Icons.flag, 'Starting the game', [
      'Everyone rolls the dice. The highest roll starts.',
      'Each player places 1 settlement and 1 road. Then it goes back the other way, and everyone places a second settlement and road.',
      'Your second settlement gives you your first cards: one for every tile it touches.',
      'Settlements may never stand right next to each other. There must be at least one empty corner between them.',
    ]),
    HelpTopic(Icons.casino, 'Your turn', [
      '1. Roll the dice.',
      '2. Every tile with that number gives cards to the towns touching it. Everyone can get cards, not just you!',
      '3. Trade if you want to.',
      '4. Build if you have the cards.',
      '5. Tap End turn.',
    ]),
    HelpTopic(Icons.landscape, 'The tiles', [
      'Forest gives Lumber. Hills give Brick. Pasture gives Wool. Fields give Grain. Mountains give Ore.',
      'The desert gives nothing.',
      'Numbers with more dots (6 and 8 are red) are rolled more often.',
      'A city gets 2 cards instead of 1.',
    ]),
    HelpTopic(Icons.construction, 'What things cost', [
      'Road: 1 Lumber + 1 Brick.',
      'Settlement: 1 Lumber + 1 Brick + 1 Wool + 1 Grain. It must be at the end of one of your roads.',
      'City: 2 Grain + 3 Ore. It replaces one of your settlements.',
      'Development card: 1 Wool + 1 Grain + 1 Ore.',
      'Hold your finger on a build button to see what it costs.',
    ]),
    HelpTopic(Icons.local_police, 'The robber and the 7', [
      'There is no tile with 7. When a 7 is rolled, nobody gets cards.',
      'Anyone with more than 7 cards must throw away half of them.',
      'Then the player who rolled moves the robber to a new tile and steals 1 card from someone living there.',
      'The tile with the robber gives no cards until the robber moves away.',
    ]),
    HelpTopic(Icons.swap_horiz, 'Trading', [
      'Tap the trade button. Pick what you give and what you want.',
      'Offer it to the other players. They can say yes or no.',
      'Or trade with the bank: 4 of the same card for 1 card you want.',
      'A harbor makes the bank cheaper: 3:1 harbors take any 3 of the same, and 2:1 harbors take 2 of their own card.',
    ]),
    HelpTopic(Icons.auto_awesome, 'Development cards', [
      'Knight: move the robber and steal a card. Play 3 knights to get Largest Army.',
      'Road Building: build 2 roads for free.',
      'Year of Plenty: take any 2 cards from the bank.',
      'Monopoly: name a resource, and everyone gives you all of theirs.',
      'Victory Point: a secret point. It counts by itself.',
      'You can play only one development card per turn, and not on the turn you bought it.',
    ]),
    HelpTopic(Icons.route, 'Longest Road and Largest Army', [
      'Longest Road: the first to have a road of 5 or more pieces in a row gets 2 points. If someone builds a longer one, they take it.',
      "Another player's town on your road breaks it in two.",
      'Largest Army: the first to play 3 knights gets 2 points. If someone plays more, they take it.',
    ]),
  ]),
  HelpChapter('large', Icons.groups, '5 and 6 players', 'With 5 or 6 players the island is bigger and there is a bonus build.', [
    HelpTopic(Icons.map, 'A bigger island', [
      'The island has 30 tiles, 2 deserts and more harbors.',
      'The bank has 24 of every card, and there are more development cards.',
    ]),
    HelpTopic(Icons.more_time, 'The bonus build', [
      'When a player ends their turn, everyone else gets a bonus build, one after the other.',
      'In your bonus build you may build and buy development cards.',
      'You may NOT trade or play cards in a bonus build.',
      'Tap Done when you are finished.',
    ]),
  ]),
  HelpChapter('seafarers', Icons.sailing, 'Seafarers', 'Sail ships across the sea to find new islands.', [
    HelpTopic(Icons.directions_boat, 'Ships', [
      'A ship costs 1 Lumber + 1 Wool.',
      'Ships go on edges next to the sea. They start from your settlement or from the end of your other ships.',
      'Ships and roads only connect at your own settlement or city.',
      'Ships count for Longest Road too.',
    ]),
    HelpTopic(Icons.open_with, 'Moving a ship', [
      'Once per turn you may move one ship: the one at the open end of a line.',
      "You can't move a ship you built this turn.",
    ]),
    HelpTopic(Icons.landscape, 'New islands', [
      'The first settlement you build on a new island gives you 2 extra points!',
      'You start the game on the big home island.',
    ]),
    HelpTopic(Icons.diamond, 'Gold fields', [
      'A gold field gives you any card you like.',
    ]),
    HelpTopic(Icons.sailing, 'The pirate', [
      'When you move the robber, you may move the pirate ship on the sea instead.',
      'The pirate steals from ships next to it. Nobody can build or move ships next to the pirate.',
    ]),
  ]),
  HelpChapter('knights', Icons.shield, 'Knights & Barbarians', 'Grow your cities, train knights and protect the island from the barbarians.', [
    HelpTopic(Icons.emoji_events, 'What is different', [
      'You play to 13 points.',
      'Your second starting piece is a city instead of a settlement.',
      'There are no development cards. There are progress cards instead.',
      'The robber waits in the desert until the barbarians have attacked for the first time.',
    ]),
    HelpTopic(Icons.description, 'Commodities', [
      'Cities on some tiles make a second card called a commodity:',
      'Forest makes Paper, Pasture makes Cloth and Mountains make Coin.',
      'Commodities pay for city improvements.',
    ]),
    HelpTopic(Icons.location_city, 'City improvements', [
      'There are 3 kinds: Trade (Cloth), Politics (Coin) and Science (Paper).',
      'Level 1 costs 1 commodity, level 2 costs 2, and so on up to level 5.',
      'At level 3 you get a power. Trade lets you swap commodities 2:1. Politics lets you make mighty knights. Science gives you a free card when a roll gives you nothing.',
      'The first to reach level 4 gets a metropolis: 2 extra points!',
      'You need at least one city to build improvements.',
    ]),
    HelpTopic(Icons.casino, 'The three dice', [
      'You roll a red die, a yellow die and an event die.',
      'The event die shows a ship or a city gate.',
      'A ship moves the barbarians one step closer.',
      'A city gate (blue, green or yellow) gives progress cards. You get one if your improvement in that color is high enough for the red die.',
    ]),
    HelpTopic(Icons.sailing, 'The barbarians', [
      'When the barbarian ship reaches the island, it attacks!',
      'The barbarians are as strong as all cities together.',
      'All active knights together defend the island.',
      'If the knights are weaker, the players with the fewest active knights each lose a city. It turns back into a settlement.',
      'If the knights win, the strongest defender gets a point.',
      'After the attack every knight goes to sleep (becomes inactive).',
    ]),
    HelpTopic(Icons.shield, 'Knights', [
      'Build a knight for 1 Wool + 1 Ore, on an empty corner along your roads.',
      'Wake it up (activate it) with 1 Grain. Only active knights defend and act.',
      'Make it stronger with 1 Wool + 1 Ore: basic, then strong, then mighty.',
      'An active knight can move along your roads, chase away a weaker knight, or chase the robber away.',
      "A knight that acted goes to sleep again. It can't act on the turn you woke it up.",
      "Other players' knights block your roads, just like their towns.",
    ]),
    HelpTopic(Icons.auto_awesome, 'Progress cards', [
      'Green cards (Science), yellow cards (Trade) and blue cards (Politics).',
      'Play them on your turn after rolling. The Alchemist is played before rolling.',
      'You may hold 4 at most. Printer and Constitution are points and count straight away.',
      'Hold your finger on a card to read what it does.',
    ]),
    HelpTopic(Icons.fort, 'City walls', [
      'A city wall costs 2 Brick. You can have 3.',
      'Each wall lets you keep 2 more cards when a 7 is rolled.',
    ]),
  ]),
  HelpChapter('fishermen', Icons.phishing, 'Fishermen', 'Catch fish from the lake and the sea and trade them for favors.', [
    HelpTopic(Icons.water, 'The lake and fishing grounds', [
      'The lake is where the desert used to be. It gives fish on 2, 3, 11 and 12.',
      'Fishing grounds lie around the coast. Each has a number.',
      'Towns touching them catch fish when the number is rolled. A city catches double.',
    ]),
    HelpTopic(Icons.shopping_basket, 'What fish buy', [
      '2 fish: chase the robber off the island.',
      '3 fish: steal a card from a player.',
      '4 fish: take any card from the bank.',
      '5 fish: build a road for free.',
      '7 fish: get a development card.',
      "Fish don't count as cards when a 7 is rolled.",
    ]),
    HelpTopic(Icons.hiking, 'The old boot', [
      'Sometimes you fish up an old boot instead of a fish!',
      'Whoever has the boot needs 1 more point to win.',
      'You can give the boot to a player who has as many points as you, or more.',
    ]),
  ]),
  HelpChapter('rivers', Icons.water, 'Rivers of Catan', 'Build by the rivers to earn gold. The richest gets a point, the poorest lose two.', [
    HelpTopic(Icons.water, 'The rivers', [
      'Two rivers run in from the sea. Swamps give nothing; the robber starts in one.',
      'The 12 also pays when a 2 is rolled.',
    ]),
    HelpTopic(Icons.paid, 'Gold coins', [
      'A house beside a river gives 1 coin. So does a road beside a river.',
      'A bridge across a river gives 3 coins. Making a house a city gives none.',
      'Pay 2 coins for any card from the bank, up to twice a turn.',
      "The robber can't steal coins, and they don't count when a 7 is rolled.",
    ]),
    HelpTopic(Icons.construction, 'Bridges', [
      'Roads can\'t cross a river. Build a bridge there instead: 2 brick and 1 wood.',
      'A bridge has to touch your road, house or city, and counts as a road. You have 3.',
    ]),
    HelpTopic(Icons.emoji_events, 'Rich and poor', [
      'The only player with the most coins is the wealthiest settler: 1 extra point.',
      'Everyone tied for the fewest coins is a poor settler: 2 points less. Even at the start!',
    ]),
  ]),
  HelpChapter('barbarians', Icons.shield, 'Barbarian Attack', 'Knights on your roads drive the barbarians off the coast.', [
    HelpTopic(Icons.sailing, 'The barbarians land', [
      'After every roll (not a 7), a barbarian lands on each coastal tile with that number.',
      'A tile with any barbarians produces nothing. A tile holds 3 at most.',
    ]),
    HelpTopic(Icons.shield, 'Knights', [
      'A knight costs 1 wool, 1 grain and 1 ore and stands on one of your roads, one per road. You have 6.',
      'When the knights on the paths around a tile outnumber its barbarians, the barbarians are beaten.',
      'Whoever has the most knights there takes the prisoners; a tie shares them.',
    ]),
    HelpTopic(Icons.emoji_events, 'Prisoners', [
      'Every 2 prisoners are worth 1 victory point.',
      'This version uses the normal development cards.',
    ]),
  ]),
  HelpChapter('explorers', Icons.explore, 'Explorers & Pirates', 'Sail into the fog, discover land and capture pirate lairs.', [
    HelpTopic(Icons.cloud, 'The fog', [
      'Only the home island and the sea around it can be seen at the start.',
      'A ship or road reveals every tile around both ends of its path.',
      'Discover a land tile and take one of its resources. Fog tiles produce nothing.',
    ]),
    HelpTopic(Icons.dangerous, 'Pirate lairs', [
      'Pirate lairs hide in the fog near the far islands. Each has strength 3.',
      'With a ship beside a lair, pay a crew (1 wool, 1 ore) to attack it, once a turn.',
      'The attack that brings it to 0 captures it: 2 victory points.',
    ]),
  ]),
  HelpChapter('caravans', Icons.route, 'The Caravans', 'Vote with wool and grain on where the camels walk.', [
    HelpTopic(Icons.water_drop, 'The oasis', [
      'The oasis sits in the middle of the island and gives nothing. The robber never goes there.',
      'The robber waits beside the board until the first 7.',
      'Three caravans set out from the oasis, where its arrows point.',
    ]),
    HelpTopic(Icons.how_to_vote, 'Voting', [
      'When a player builds a house or a city, a camel moves at the end of their turn (one per building).',
      'Starting with that player, everyone secretly bids wool and grain. Bids are always spent.',
      'The biggest bid places the camel. A tie goes to the player whose turn it was.',
      'The camel goes on a path at the front of any caravan. A caravan stops when it meets another.',
    ]),
    HelpTopic(Icons.emoji_events, 'What camels are worth', [
      'Your road beside a camel counts as 2 roads for Longest Road.',
      'Your house or city with camels on two of its paths is worth 1 extra point.',
      'There are 22 camels. Play to 12 points.',
    ]),
  ]),
  HelpChapter('duo', Icons.people, 'Catan for two', 'Rules that make a 2-player game feel full.', [
    HelpTopic(Icons.person_outline, 'Two neutral players', [
      'Two grey neutral players start with one house each. They never get cards.',
      'Every time you build a road, a neutral player gets a free road. A house gets them a house (or a road if they have no room).',
      'A neutral player can take Longest Road!',
    ]),
    HelpTopic(Icons.casino, 'Roll twice', [
      'You roll two times each turn. The two totals are always different.',
      'Both rolls pay out. If one is a 7, the robber comes after the other roll pays.',
    ]),
    HelpTopic(Icons.token, 'Trade tokens', [
      'You start with 5. A new house by the desert gives 2, on the coast 1, both 3.',
      'Once a turn, spend tokens on a forced trade (take 2 random cards from the other player, give 2 back) or send the robber to the desert.',
      'It costs 1 token while you are not ahead, 2 when you are.',
      'Turn in a played knight for 2 tokens, once a turn.',
    ]),
  ]),
  HelpChapter('variants', Icons.extension, 'Extra rules', 'Small rules you can turn on in the settings.', [
    HelpTopic(Icons.favorite, 'Friendly robber', [
      'The robber may not go next to a player who has only 2 points or fewer.',
    ]),
    HelpTopic(Icons.anchor, 'Harbormaster', [
      'A settlement on a harbor is 1 harbor point, a city on a harbor is 2.',
      'The first with 3 harbor points gets 2 extra points. Someone with more takes it.',
    ]),
    HelpTopic(Icons.style, 'Balanced dice', [
      'Instead of rolling, the game draws from a deck of all 36 dice results.',
      'So every number comes up as often as it should. The deck is shuffled again when only 5 cards are left.',
    ]),
  ]),
  HelpChapter('app', Icons.phone_android, 'Using the app', 'Little tricks that make playing easier.', [
    HelpTopic(Icons.touch_app, 'Buttons', [
      'A pale button means you can\'t use it right now. Tap it anyway to see why.',
      'On a phone, the first tap on the board zooms in. Tap again to place your piece.',
      'Made a mistake? Tap Undo to take back a build or a bank trade from this turn.',
    ]),
    HelpTopic(Icons.bluetooth, 'Playing on several phones', [
      'One phone taps Host, the others tap Join. No internet needed.',
      'Tap Hurry up to nudge a slow player.',
      'If a phone loses the game, tap Rejoin game on its start screen.',
      'The host can pause the game and carry on later.',
    ]),
    HelpTopic(Icons.people, 'Sharing one phone', [
      'Pass the phone around. The game hides your cards until the next player taps "show my cards".',
      'Your game is saved after every move, so you can carry on later.',
    ]),
    HelpTopic(Icons.bar_chart, 'Statistics', [
      'Tap the chart button to see which numbers came up most and what everyone got.',
    ]),
  ]),
];

// ---------------------------------------------------------------------------
// Norsk

const _norwegian = <HelpChapter>[
  HelpChapter('basics', Icons.hexagon, 'Grunnspillet', 'Bygg byer på en øy, samle kort og bli først til å nå vinnerpoengene.', [
    HelpTopic(Icons.emoji_events, 'Hvordan vinner jeg?', [
      'Bli først til å få like mange poeng som pokalen viser (vanligvis 10).',
      'Et hus er 1 poeng. En by er 2 poeng.',
      'Lengste vei og Største hær gir 2 poeng hver. Noen utviklingskort er 1 poeng.',
    ]),
    HelpTopic(Icons.flag, 'Starten av spillet', [
      'Alle kaster terningene. Den som får høyest, starter.',
      'Hver spiller setter ut 1 hus og 1 vei. Så går det motsatt vei, og alle setter ut et hus og vei til.',
      'Det andre huset gir deg dine første kort: ett for hver rute det står ved.',
      'Hus kan aldri stå rett ved siden av hverandre. Det må være minst ett tomt hjørne mellom dem.',
    ]),
    HelpTopic(Icons.casino, 'Din tur', [
      '1. Kast terningene.',
      '2. Alle ruter med det tallet gir kort til husene som står ved dem. Alle kan få kort, ikke bare du!',
      '3. Bytt hvis du vil.',
      '4. Bygg hvis du har kortene.',
      '5. Trykk Avslutt tur.',
    ]),
    HelpTopic(Icons.landscape, 'Rutene', [
      'Skogen gir Skog-kort. Bakkene gir Murstein. Beitet gir Sau. Åkeren gir Strå. Fjellet gir Malm.',
      'Ørkenen gir ingenting.',
      'Tall med flere prikker (6 og 8 er røde) kommer oftere.',
      'En by får 2 kort i stedet for 1.',
    ]),
    HelpTopic(Icons.construction, 'Hva ting koster', [
      'Vei: 1 Skog + 1 Murstein.',
      'Hus: 1 Skog + 1 Murstein + 1 Sau + 1 Strå. Det må stå ved enden av en av veiene dine.',
      'By: 2 Strå + 3 Malm. Den bytter ut et av husene dine.',
      'Utviklingskort: 1 Sau + 1 Strå + 1 Malm.',
      'Hold fingeren på en byggeknapp for å se hva den koster.',
    ]),
    HelpTopic(Icons.local_police, 'Røveren og 7', [
      'Ingen rute har tallet 7. Når noen kaster 7, får ingen kort.',
      'Alle som har mer enn 7 kort, må kaste halvparten.',
      'Så flytter den som kastet røveren til en ny rute og stjeler 1 kort fra noen som bor der.',
      'Ruten med røveren gir ingen kort før røveren flytter seg.',
    ]),
    HelpTopic(Icons.swap_horiz, 'Bytte', [
      'Trykk på bytteknappen. Velg hva du gir og hva du vil ha.',
      'Tilby det til de andre spillerne. De kan si ja eller nei.',
      'Eller bytt med banken: 4 like kort for 1 kort du vil ha.',
      'En havn gjør banken billigere: 3:1-havner tar 3 like kort, og 2:1-havner tar 2 av sitt eget kort.',
    ]),
    HelpTopic(Icons.auto_awesome, 'Utviklingskort', [
      'Ridder: flytt røveren og stjel et kort. Spill 3 riddere for å få Største hær.',
      'Veibygging: bygg 2 veier gratis.',
      'Overflod: ta hvilke som helst 2 kort fra banken.',
      'Monopol: si et kort, og alle gir deg alle de har av det.',
      'Seierspoeng: et hemmelig poeng. Det teller av seg selv.',
      'Du kan bare spille ett utviklingskort per tur, og ikke samme tur som du kjøpte det.',
    ]),
    HelpTopic(Icons.route, 'Lengste vei og Største hær', [
      'Lengste vei: den første med en vei på 5 eller flere biter på rad får 2 poeng. Bygger noen en lengre vei, tar de den.',
      'Et hus til en annen spiller på veien din deler den i to.',
      'Største hær: den første som spiller 3 riddere får 2 poeng. Spiller noen flere, tar de den.',
    ]),
  ]),
  HelpChapter('large', Icons.groups, '5 og 6 spillere', 'Med 5 eller 6 spillere er øya større, og alle får en ekstra byggerunde.', [
    HelpTopic(Icons.map, 'En større øy', [
      'Øya har 30 ruter, 2 ørkener og flere havner.',
      'Banken har 24 av hvert kort, og det er flere utviklingskort.',
    ]),
    HelpTopic(Icons.more_time, 'Ekstra byggerunde', [
      'Når en spiller avslutter turen sin, får alle de andre bygge, én etter én.',
      'I den ekstra byggerunden kan du bygge og kjøpe utviklingskort.',
      'Du kan IKKE bytte eller spille kort da.',
      'Trykk Ferdig når du er ferdig.',
    ]),
  ]),
  HelpChapter('seafarers', Icons.sailing, 'Sjøfarere', 'Seil skip over havet for å finne nye øyer.', [
    HelpTopic(Icons.directions_boat, 'Skip', [
      'Et skip koster 1 Skog + 1 Sau.',
      'Skip står på kanter ved havet. De starter fra huset ditt eller fra enden av de andre skipene dine.',
      'Skip og veier henger bare sammen ved ditt eget hus eller by.',
      'Skip teller også med på Lengste vei.',
    ]),
    HelpTopic(Icons.open_with, 'Flytte et skip', [
      'Én gang per tur kan du flytte ett skip: det som står ytterst på en rekke.',
      'Du kan ikke flytte et skip du bygde denne turen.',
    ]),
    HelpTopic(Icons.landscape, 'Nye øyer', [
      'Det første huset du bygger på en ny øy, gir deg 2 ekstra poeng!',
      'Du starter spillet på den store hjemøya.',
    ]),
    HelpTopic(Icons.diamond, 'Gullfelt', [
      'Et gullfelt gir deg akkurat det kortet du vil ha.',
    ]),
    HelpTopic(Icons.sailing, 'Piraten', [
      'Når du flytter røveren, kan du flytte piratskipet på havet i stedet.',
      'Piraten stjeler fra skip ved siden av seg. Ingen kan bygge eller flytte skip ved piraten.',
    ]),
  ]),
  HelpChapter('knights', Icons.shield, 'Riddere og barbarer', 'Gjør byene dine større, tren riddere og beskytt øya mot barbarene.', [
    HelpTopic(Icons.emoji_events, 'Hva er annerledes', [
      'Dere spiller til 13 poeng.',
      'Den andre startbrikken din er en by i stedet for et hus.',
      'Det finnes ingen utviklingskort. I stedet er det fremskrittskort.',
      'Røveren venter i ørkenen til barbarene har angrepet for første gang.',
    ]),
    HelpTopic(Icons.description, 'Handelsvarer', [
      'Byer på noen ruter lager et ekstra kort som heter handelsvare:',
      'Skog lager Papir, Beite lager Tøy og Fjell lager Mynt.',
      'Handelsvarer betaler for byforbedringer.',
    ]),
    HelpTopic(Icons.location_city, 'Byforbedringer', [
      'Det finnes 3 slags: Handel (Tøy), Politikk (Mynt) og Vitenskap (Papir).',
      'Nivå 1 koster 1 handelsvare, nivå 2 koster 2, og så videre opp til nivå 5.',
      'På nivå 3 får du en kraft. Handel lar deg bytte handelsvarer 2:1. Politikk lar deg lage mektige riddere. Vitenskap gir deg et gratis kort når et kast ikke gir deg noe.',
      'Den første som når nivå 4, får en storby: 2 ekstra poeng!',
      'Du trenger minst én by for å bygge forbedringer.',
    ]),
    HelpTopic(Icons.casino, 'De tre terningene', [
      'Du kaster en rød terning, en gul terning og en hendelsesterning.',
      'Hendelsesterningen viser et skip eller en byport.',
      'Et skip flytter barbarene ett steg nærmere.',
      'En byport (blå, grønn eller gul) gir fremskrittskort. Du får et hvis forbedringen din i den fargen er høy nok for den røde terningen.',
    ]),
    HelpTopic(Icons.sailing, 'Barbarene', [
      'Når barbarskipet kommer frem til øya, angriper det!',
      'Barbarene er like sterke som alle byene til sammen.',
      'Alle aktive riddere til sammen forsvarer øya.',
      'Hvis ridderne er svakere, mister spillerne med færrest aktive riddere hver sin by. Den blir et hus igjen.',
      'Hvis ridderne vinner, får den sterkeste forsvareren et poeng.',
      'Etter angrepet sovner alle riddere (blir inaktive).',
    ]),
    HelpTopic(Icons.shield, 'Riddere', [
      'Bygg en ridder for 1 Sau + 1 Malm, på et tomt hjørne langs veiene dine.',
      'Vekk den (aktiver den) med 1 Strå. Bare aktive riddere forsvarer og gjør ting.',
      'Gjør den sterkere med 1 Sau + 1 Malm: vanlig, så sterk, så mektig.',
      'En aktiv ridder kan gå langs veiene dine, jage bort en svakere ridder eller jage bort røveren.',
      'En ridder som har gjort noe, sovner igjen. Den kan ikke gjøre noe samme tur som du vekket den.',
      'Ridderne til de andre sperrer veiene dine, akkurat som husene deres.',
    ]),
    HelpTopic(Icons.auto_awesome, 'Fremskrittskort', [
      'Grønne kort (Vitenskap), gule kort (Handel) og blå kort (Politikk).',
      'Spill dem på din tur etter at du har kastet. Alkymisten spilles før du kaster.',
      'Du kan ha 4 på hånden. Trykkeri og Grunnlov er poeng og teller med en gang.',
      'Hold fingeren på et kort for å lese hva det gjør.',
    ]),
    HelpTopic(Icons.fort, 'Bymurer', [
      'En bymur koster 2 Murstein. Du kan ha 3.',
      'Hver mur lar deg beholde 2 kort til når noen kaster 7.',
    ]),
  ]),
  HelpChapter('fishermen', Icons.phishing, 'Fiskerne', 'Fang fisk fra innsjøen og havet, og bytt dem mot hjelp.', [
    HelpTopic(Icons.water, 'Innsjøen og fiskeplassene', [
      'Innsjøen ligger der ørkenen var. Den gir fisk på 2, 3, 11 og 12.',
      'Fiskeplassene ligger rundt kysten. Hver har et tall.',
      'Hus som står ved dem, fanger fisk når tallet kommer. En by fanger dobbelt.',
    ]),
    HelpTopic(Icons.shopping_basket, 'Hva fisk kan kjøpe', [
      '2 fisk: jag røveren bort fra øya.',
      '3 fisk: stjel et kort fra en spiller.',
      '4 fisk: ta hvilket som helst kort fra banken.',
      '5 fisk: bygg en vei gratis.',
      '7 fisk: få et utviklingskort.',
      'Fisk teller ikke som kort når noen kaster 7.',
    ]),
    HelpTopic(Icons.hiking, 'Den gamle støvelen', [
      'Noen ganger fisker du opp en gammel støvel i stedet for fisk!',
      'Den som har støvelen, trenger 1 poeng ekstra for å vinne.',
      'Du kan gi støvelen til en spiller som har like mange poeng som deg, eller flere.',
    ]),
  ]),
  HelpChapter('rivers', Icons.water, 'Elvene', 'Bygg ved elvene for å tjene gull. Den rikeste får et poeng, de fattigste mister to.', [
    HelpTopic(Icons.water, 'Elvene', [
      'To elver renner inn fra havet. Sump gir ingenting; røveren starter i en sump.',
      '12 betaler også når det kastes 2.',
    ]),
    HelpTopic(Icons.paid, 'Gullmynter', [
      'Et hus ved en elv gir 1 mynt. Det gjør en vei ved en elv også.',
      'En bro over en elv gir 3 mynter. Å gjøre et hus til en by gir ingen.',
      'Betal 2 mynter for et valgfritt kort fra banken, opptil to ganger per tur.',
      'Røveren kan ikke stjele mynter, og de telles ikke når det kastes 7.',
    ]),
    HelpTopic(Icons.construction, 'Broer', [
      'Veier kan ikke gå over en elv. Bygg en bro der i stedet: 2 murstein og 1 skog.',
      'En bro må røre veien, huset eller byen din, og teller som en vei. Du har 3.',
    ]),
    HelpTopic(Icons.emoji_events, 'Rik og fattig', [
      'Den eneste med flest mynter er den rikeste: 1 ekstra poeng.',
      'Alle som har færrest mynter er fattige: 2 poeng mindre. Også i starten!',
    ]),
  ]),
  HelpChapter('barbarians', Icons.shield, 'Barbarangrep', 'Riddere på veiene dine jager barbarene bort fra kysten.', [
    HelpTopic(Icons.sailing, 'Barbarene går i land', [
      'Etter hvert kast (ikke 7) går en barbar i land på hver kystrute med det tallet.',
      'En rute med barbarer gir ingenting. Det er plass til høyst 3 på en rute.',
    ]),
    HelpTopic(Icons.shield, 'Riddere', [
      'En ridder koster 1 ull, 1 korn og 1 malm og står på en av veiene dine, én per vei. Du har 6.',
      'Når ridderne på stiene rundt en rute er flere enn barbarene, er barbarene slått.',
      'Den med flest riddere der tar fangene; ved likt deles de.',
    ]),
    HelpTopic(Icons.emoji_events, 'Fanger', [
      'Hver 2. fange er verdt 1 seierspoeng.',
      'Denne versjonen bruker de vanlige utviklingskortene.',
    ]),
  ]),
  HelpChapter('explorers', Icons.explore, 'Oppdagere og pirater', 'Seil inn i tåken, oppdag land og ta piratreder.', [
    HelpTopic(Icons.cloud, 'Tåken', [
      'Bare hjemøya og havet rundt den synes i starten.',
      'Et skip eller en vei avslører alle rutene rundt begge ender av stien.',
      'Oppdager du en landrute, får du en av råvarene der. Ruter i tåke gir ingenting.',
    ]),
    HelpTopic(Icons.dangerous, 'Piratreder', [
      'Piratreder skjuler seg i tåken nær de fjerne øyene. Hvert har styrke 3.',
      'Med et skip ved siden av et rede kan du betale et mannskap (1 ull, 1 malm) og angripe, én gang per tur.',
      'Angrepet som bringer det til 0 tar redet: 2 seierspoeng.',
    ]),
  ]),
  HelpChapter('caravans', Icons.route, 'Karavanene', 'Stem med ull og korn på hvor kamelene går.', [
    HelpTopic(Icons.water_drop, 'Oasen', [
      'Oasen ligger midt på øya og gir ingenting. Røveren går aldri dit.',
      'Røveren venter ved siden av brettet til den første 7-eren.',
      'Tre karavaner drar ut fra oasen, dit pilene peker.',
    ]),
    HelpTopic(Icons.how_to_vote, 'Avstemning', [
      'Når noen bygger et hus eller en by, flytter en kamel seg på slutten av turen (én per bygning).',
      'Alle byr ull og korn, med start hos den spilleren. Budet brukes uansett.',
      'Høyeste bud setter ut kamelen. Ved likt bud bestemmer den som hadde turen.',
      'Kamelen går på en sti foran en av karavanene. En karavane stopper når den møter en annen.',
    ]),
    HelpTopic(Icons.emoji_events, 'Hva kameler er verdt', [
      'Veien din ved en kamel teller som 2 veier for Lengste vei.',
      'Huset eller byen din med kameler på to av stiene er verdt 1 ekstra poeng.',
      'Det finnes 22 kameler. Spill til 12 poeng.',
    ]),
  ]),
  HelpChapter('duo', Icons.people, 'Catan for to', 'Regler som gjør et spill for to fullt og spennende.', [
    HelpTopic(Icons.person_outline, 'To nøytrale spillere', [
      'To grå nøytrale spillere starter med ett hus hver. De får aldri kort.',
      'Hver gang du bygger en vei, får en nøytral spiller en gratis vei. Et hus gir dem et hus (eller en vei hvis de ikke har plass).',
      'En nøytral spiller kan ta Lengste vei!',
    ]),
    HelpTopic(Icons.casino, 'Kast to ganger', [
      'Du kaster to ganger hver tur. De to summene er alltid forskjellige.',
      'Begge kastene betaler. Er ett av dem 7, kommer røveren etter at det andre har betalt.',
    ]),
    HelpTopic(Icons.token, 'Byttemerker', [
      'Du starter med 5. Et nytt hus ved ørkenen gir 2, ved kysten 1, begge 3.',
      'Én gang per tur kan du bruke merker på et tvunget bytte (ta 2 tilfeldige kort fra den andre, gi 2 tilbake) eller sende røveren til ørkenen.',
      'Det koster 1 merke når du ikke leder, 2 når du leder.',
      'Lever inn en spilt ridder for 2 merker, én gang per tur.',
    ]),
  ]),
  HelpChapter('variants', Icons.extension, 'Ekstra regler', 'Små regler du kan slå på i innstillingene.', [
    HelpTopic(Icons.favorite, 'Snill røver', [
      'Røveren kan ikke settes ved en spiller som bare har 2 poeng eller færre.',
    ]),
    HelpTopic(Icons.anchor, 'Havnesjef', [
      'Et hus ved en havn er 1 havnepoeng, en by ved en havn er 2.',
      'Den første med 3 havnepoeng får 2 ekstra poeng. Får noen flere, tar de det.',
    ]),
    HelpTopic(Icons.style, 'Rettferdige terninger', [
      'I stedet for å kaste trekker spillet fra en bunke med alle de 36 terningkastene.',
      'Da kommer alle tall så ofte som de skal. Bunken stokkes på nytt når bare 5 kort er igjen.',
    ]),
  ]),
  HelpChapter('app', Icons.phone_android, 'Bruke appen', 'Små triks som gjør det lettere å spille.', [
    HelpTopic(Icons.touch_app, 'Knapper', [
      'En blek knapp betyr at du ikke kan bruke den akkurat nå. Trykk på den likevel for å se hvorfor.',
      'På mobil zoomer brettet inn ved første trykk. Trykk igjen for å sette ut brikken.',
      'Gjort en feil? Trykk Angre for å ta tilbake et bygg eller et bytte med banken denne turen.',
    ]),
    HelpTopic(Icons.bluetooth, 'Spille på flere telefoner', [
      'Én telefon trykker Vert, de andre trykker Bli med. Du trenger ikke internett.',
      'Trykk Skynd deg for å mase på en treg spiller.',
      'Mister en telefon spillet, trykk Bli med igjen på startskjermen.',
      'Verten kan sette spillet på pause og fortsette senere.',
    ]),
    HelpTopic(Icons.people, 'Dele én telefon', [
      'Send telefonen rundt. Spillet skjuler kortene dine til neste spiller trykker «vis kortene mine».',
      'Spillet lagres etter hvert trekk, så dere kan fortsette senere.',
    ]),
    HelpTopic(Icons.bar_chart, 'Statistikk', [
      'Trykk på diagramknappen for å se hvilke tall som kom mest og hva alle fikk.',
    ]),
  ]),
];
