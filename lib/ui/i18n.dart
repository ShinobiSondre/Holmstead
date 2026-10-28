import 'package:flutter/widgets.dart';

import '../net/saved_games.dart';

/// The languages the app speaks. Every phone picks its own.
enum Lang { en, no }

/// The language on this device. The whole app rebuilds when it changes.
class Language extends ValueNotifier<Lang> {
  Language() : super(Lang.en);
  static final instance = Language();

  bool get norwegian => value == Lang.no;

  void set(Lang l) {
    if (value == l) return;
    value = l;
    SavedGames.remember({'lang': l == Lang.no ? 'no' : 'en'});
    _rebuildEverything();
  }

  /// Redraws every screen that is open, keeping where everyone is.
  static void _rebuildEverything() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(mark);
  }

  /// Uses the saved choice, or else the phone's own language.
  Future<void> load(String? deviceLanguage) async {
    final saved = (await SavedGames.choices())['lang'];
    value = saved == 'no'
        ? Lang.no
        : saved == 'en'
            ? Lang.en
            : const ['nb', 'nn', 'no'].contains(deviceLanguage)
                ? Lang.no
                : Lang.en;
  }
}

/// Picks the text for the current language.
String tr(String en, String no) => Language.instance.value == Lang.no ? no : en;

/// Messages from the game rules (and the host) come in English; this
/// translates them for the screen.
String tRule(String message) {
  if (!Language.instance.norwegian) return message;
  final exact = _ruleMessages[message];
  if (exact != null) return exact;
  for (final (pattern, make) in _rulePatterns) {
    final m = pattern.firstMatch(message);
    if (m != null) return make(m);
  }
  return message;
}

const _ruleMessages = <String, String>{
  'The game is over.': 'Spillet er over.',
  'Unknown player.': 'Ukjent spiller.',
  "It's not your turn.": 'Det er ikke din tur.',
  "You can't do that right now.": 'Det kan du ikke gjøre akkurat nå.',
  "There's no gold to pick.": 'Det er ikke noe gull å velge.',
  "You aren't owed any gold.": 'Du har ikke noe gull til gode.',
  'Invalid cards.': 'Ugyldige kort.',
  "The bank doesn't have those cards.": 'Banken har ikke de kortene.',
  "You can't discard right now.": 'Du kan ikke kaste kort nå.',
  "You don't need to discard.": 'Du trenger ikke kaste kort.',
  "You don't have those cards.": 'Du har ikke de kortene.',
  'Invalid tile.': 'Ugyldig rute.',
  'The robber stays on land.': 'Røveren blir på land.',
  'The pirate must move to a different spot.': 'Piraten må flyttes til et annet sted.',
  'The robber must move to a different tile.': 'Røveren må flyttes til en annen rute.',
  "You can't steal from that player.": 'Du kan ikke stjele fra den spilleren.',
  'Invalid spot.': 'Ugyldig plass.',
  "You can't build a settlement there.": 'Du kan ikke bygge et hus der.',
  'You have no settlements left.': 'Du har ingen hus igjen.',
  "You can't afford a settlement.": 'Du har ikke råd til et hus.',
  'The road must touch the settlement you just placed.': 'Veien må stå inntil huset du nettopp satte ut.',
  'You have no roads left.': 'Du har ingen veier igjen.',
  "You can't build a road there.": 'Du kan ikke bygge en vei der.',
  "You can't afford a road.": 'Du har ikke råd til en vei.',
  'Ships are only in Seafarers.': 'Skip finnes bare i Sjøfarere.',
  'The ship must touch the settlement you just placed.': 'Skipet må stå inntil huset du nettopp satte ut.',
  'You have no ships left.': 'Du har ingen skip igjen.',
  "You can't put a ship there.": 'Du kan ikke sette et skip der.',
  "You can't afford a ship.": 'Du har ikke råd til et skip.',
  'You can only move one ship per turn.': 'Du kan bare flytte ett skip per tur.',
  "That ship can't move.": 'Det skipet kan ikke flyttes.',
  "The ship can't go there.": 'Skipet kan ikke seile dit.',
  'You have no cities left.': 'Du har ingen byer igjen.',
  "You can't afford a city.": 'Du har ikke råd til en by.',
  'Cities must replace one of your settlements.': 'En by må erstatte et av husene dine.',
  'No development cards left.': 'Det er ingen utviklingskort igjen.',
  "You can't afford a development card.": 'Du har ikke råd til et utviklingskort.',
  'You can only play one development card per turn.': 'Du kan bare spille ett utviklingskort per tur.',
  "You can't play a card on the turn you bought it.": 'Du kan ikke spille et kort samme tur som du kjøpte det.',
  "You don't have that card.": 'Du har ikke det kortet.',
  'There is nowhere to build a road or ship.': 'Det er ingen plass å bygge en vei eller et skip.',
  'There is nowhere to build a road.': 'Det er ingen plass å bygge en vei.',
  'Invalid trade.': 'Ugyldig bytte.',
  "You can't trade a resource for itself.": 'Du kan ikke bytte et kort mot det samme kortet.',
  'A trade needs cards on both sides.': 'Et bytte trenger kort på begge sider.',
  'There is no trade offer.': 'Det er ikke noe byttetilbud.',
  "You can't answer your own offer.": 'Du kan ikke svare på ditt eget tilbud.',
  "You don't have the cards they want.": 'Du har ikke kortene de vil ha.',
  'Only the player who made the offer can confirm it.': 'Bare den som laget tilbudet kan godta det.',
  "That player hasn't accepted.": 'Den spilleren har ikke sagt ja.',
  "You don't have those cards anymore.": 'Du har ikke de kortene lenger.',
  "They don't have those cards anymore.": 'De har ikke de kortene lenger.',
  'Only the player who made the offer can cancel it.': 'Bare den som laget tilbudet kan avbryte det.',
  'Victory point cards are never played. They count for you automatically and stay secret.':
      'Seierspoengkort spilles aldri. De teller av seg selv og er hemmelige.',
  'The bank is out of cards.': 'Banken er tom for kort.',
  'Pick resources, not commodities.': 'Velg råvarer, ikke handelsvarer.',
  'Pick a resource, not a commodity.': 'Velg en råvare, ikke en handelsvare.',
  'Knights & Barbarians has progress cards instead of development cards.':
      'Riddere og barbarer har fremskrittskort i stedet for utviklingskort.',
  'That is only in Knights & Barbarians.': 'Det finnes bare i Riddere og barbarer.',
  'During the bonus build you can only build and buy development cards. Play cards on your own turn.':
      'I den ekstra byggerunden kan du bare bygge og kjøpe utviklingskort. Spill kort på din egen tur.',
  // Knights & Barbarians
  'Both your basic knights are on the board.': 'Begge de vanlige ridderne dine er på brettet.',
  "You can't afford a knight.": 'Du har ikke råd til en ridder.',
  'A knight goes on an empty corner along your roads.': 'En ridder står på et tomt hjørne langs veiene dine.',
  'That is not your knight.': 'Det er ikke din ridder.',
  'That knight is already active.': 'Den ridderen er allerede aktiv.',
  'Activating a knight costs 1 grain.': 'Det koster 1 strå å aktivere en ridder.',
  'That knight is already mighty.': 'Den ridderen er allerede mektig.',
  'A knight can only be promoted once a turn.': 'En ridder kan bare forfremmes én gang per tur.',
  'Mighty knights need the Fortress (politics level 3).': 'Mektige riddere trenger Festningen (politikk nivå 3).',
  'Mighty knights need the Fortress.': 'Mektige riddere trenger Festningen.',
  'Both your knights of the next level are on the board.': 'Begge ridderne dine på neste nivå er allerede på brettet.',
  'Promoting a knight costs 1 wool and 1 ore.': 'Det koster 1 sau og 1 malm å forfremme en ridder.',
  'Only an active knight can move.': 'Bare en aktiv ridder kan flytte seg.',
  'A knight activated this turn has to wait until next turn.': 'En ridder som ble aktivert denne turen, må vente til neste tur.',
  'The knight can only go along your roads, to a free corner or a weaker knight.':
      'Ridderen kan bare gå langs veiene dine, til et ledig hjørne eller en svakere ridder.',
  'No knight is retreating.': 'Ingen ridder trekker seg tilbake.',
  'It is not your knight.': 'Det er ikke din ridder.',
  'Pick a free corner along your roads.': 'Velg et ledig hjørne langs veiene dine.',
  'The robber stays put until the barbarians first attack.': 'Røveren blir stående til barbarene angriper første gang.',
  'An active knight next to the robber can chase it away.': 'En aktiv ridder ved siden av røveren kan jage den bort.',
  'A city wall costs 2 brick.': 'En bymur koster 2 murstein.',
  'A wall goes around one of your cities.': 'En mur står rundt en av byene dine.',
  'This improvement is already at the top.': 'Denne forbedringen er allerede på toppen.',
  'City improvements need at least one city.': 'Byforbedringer trenger minst én by.',
  'The Alchemist is played before you roll.': 'Alkymisten spilles før du kaster.',
  'Roll the dice first. Only the Alchemist comes before the roll.': 'Kast terningene først. Bare Alkymisten kommer før kastet.',
  "You can't play cards right now.": 'Du kan ikke spille kort akkurat nå.',
  'Finish the trade offer first.': 'Gjør ferdig byttetilbudet først.',
  'You need a city without a wall (and at most 3 walls).': 'Du trenger en by uten mur (og høyst 3 murer).',
  'You have no settlement to upgrade.': 'Du har ikke noe hus å oppgradere.',
  'Medicine still needs 2 ore and 1 grain.': 'Medisin trenger fortsatt 2 malm og 1 strå.',
  'None of your knights can be promoted.': 'Ingen av ridderne dine kan forfremmes.',
  'All your knights are already active.': 'Alle ridderne dine er allerede aktive.',
  'Nobody else has a knight.': 'Ingen andre har en ridder.',
  'No other knight stands on your roads.': 'Ingen andre riddere står på veiene dine.',
  'There is no open road to remove.': 'Det er ingen åpen vei å fjerne.',
  'There are no numbers to swap.': 'Det er ingen tall å bytte.',
  'The merchant must go next to one of your settlements or cities.': 'Kjøpmannen må stå ved et av husene eller byene dine.',
  'Nobody with more points than you has cards.': 'Ingen med flere poeng enn deg har kort.',
  'Nobody else has progress cards.': 'Ingen andre har fremskrittskort.',
  'You need resources to offer.': 'Du trenger råvarer å tilby.',
  'Pick both dice, 1 to 6.': 'Velg begge terningene, 1 til 6.',
  'Pick one of your cities without a wall.': 'Velg en av byene dine uten mur.',
  'Pick two number tokens (not 2, 12, 6 or 8).': 'Velg to tallbrikker (ikke 2, 12, 6 eller 8).',
  'Pick one of your settlements.': 'Velg et av husene dine.',
  'Pick one or two of your knights.': 'Velg en eller to av ridderne dine.',
  'Pick knights that can be promoted.': 'Velg riddere som kan forfremmes.',
  'You have no knight of the next level left.': 'Du har ingen ridder på neste nivå igjen.',
  'Offer one resource to each player.': 'Tilby én råvare til hver spiller.',
  'Offer resources, not commodities.': 'Tilby råvarer, ikke handelsvarer.',
  'Pick a player with more points than you.': 'Velg en spiller med flere poeng enn deg.',
  'Take 2 of their cards.': 'Ta 2 av kortene deres.',
  'Put the merchant next to your settlement or city.': 'Sett kjøpmannen ved huset eller byen din.',
  'Pick the card to trade 2:1.': 'Velg kortet du vil bytte 2:1.',
  'Name a commodity.': 'Velg en handelsvare.',
  'Name a resource.': 'Velg en råvare.',
  'Move the robber to another land tile.': 'Flytt røveren til en annen landrute.',
  'Pick a player with a knight.': 'Velg en spiller med en ridder.',
  'Pick a road with a loose end.': 'Velg en vei med en løs ende.',
  'Pick a knight on one of your roads.': 'Velg en ridder på en av veiene dine.',
  'Pick a player and one of their cards.': 'Velg en spiller og ett av kortene deres.',
  'Pick one of their cards.': 'Velg ett av kortene deres.',
  "They don't have that card.": 'De har ikke det kortet.',
  'Point cards count by themselves.': 'Poengkort teller av seg selv.',
  'Nobody is owed cards.': 'Ingen har kort til gode.',
  "You don't owe any cards.": 'Du skylder ingen kort.',
  'Give commodities.': 'Gi handelsvarer.',
  'Nothing to pick.': 'Ingenting å velge.',
  'Wait for the other player.': 'Vent på den andre spilleren.',
  "You can't pick that corner.": 'Du kan ikke velge det hjørnet.',
  'No city is being pillaged.': 'Ingen by blir plyndret.',
  'The barbarians are not after your cities.': 'Barbarene er ikke ute etter byene dine.',
  'Pick one of your cities (not a metropolis).': 'Velg en av byene dine (ikke en storby).',
  'There is nothing to pick.': 'Det er ingenting å velge.',
  'Wait for your turn to pick.': 'Vent på din tur til å velge.',
  'You may keep your cards.': 'Du kan beholde kortene dine.',
  "You don't need to put a card back.": 'Du trenger ikke legge tilbake et kort.',
  // Merchants & Raiders
  'There are no fish in this game.': 'Det er ikke fisk i dette spillet.',
  'Roll the dice first.': 'Kast terningene først.',
  'The robber is already off the board.': 'Røveren er allerede borte fra brettet.',
  'Nobody has any cards to steal.': 'Ingen har kort å stjele.',
  'Pick a player who has cards.': 'Velg en spiller som har kort.',
  'The bank has none of that.': 'Banken har ingen av det.',
  'This game has no development cards.': 'Dette spillet har ingen utviklingskort.',
  'Pick who to steal from.': 'Velg hvem du stjeler fra.',
  'Pick a resource.': 'Velg en råvare.',
  'There is no old boot in this game.': 'Det er ingen gammel støvel i dette spillet.',
  "You don't have the old boot.": 'Du har ikke den gamle støvelen.',
  'Pick another player.': 'Velg en annen spiller.',
  'The boot can only go to someone with at least as many points as you.':
      'Støvelen kan bare gis til noen med minst like mange poeng som deg.',
  // From the host
  'That game has already started.': 'Det spillet har allerede startet.',
  'That game is full.': 'Det spillet er fullt.',
  'The other phone has a different version of Hexlands. Install the same version on both.':
      'Den andre telefonen har en annen versjon av Hexlands. Installer samme versjon på begge.',
  "That move can't be taken back.": 'Det trekket kan ikke angres.',
  'Not connected to the host.': 'Ikke koblet til verten.',
  'Wait for your turn.': 'Vent på din tur.',
};

final _rulePatterns = <(RegExp, String Function(RegExpMatch))>[
  (RegExp(r'^Pick exactly (\d+) cards?\.$'), (m) => 'Velg nøyaktig ${m[1]} kort.'),
  (RegExp(r'^You must discard exactly (\d+) cards\.$'), (m) => 'Du må kaste nøyaktig ${m[1]} kort.'),
  (RegExp(r'^You must give (\d+) (\w+) per card\.$'), (m) => 'Du må gi ${m[1]} ${m[2]} per kort.'),
  (RegExp(r'^That trade gets you (\d+) card\(s\), not (\d+)\.$'), (m) => 'Det byttet gir deg ${m[1]} kort, ikke ${m[2]}.'),
  (RegExp(r'^Give exactly (\d+) cards?\.$'), (m) => 'Gi nøyaktig ${m[1]} kort.'),
  (RegExp(r'^You already have (\d+) city walls\.$'), (m) => 'Du har allerede ${m[1]} bymurer.'),
  (RegExp(r'^The next level costs (\d+) (\w+)\.$'), (m) => 'Neste nivå koster ${m[1]} ${m[2]}.'),
  (RegExp(r'^(.+) has no commodities\.$'), (m) => '${m[1]} har ingen handelsvarer.'),
  (RegExp(r'^That takes (\d+) fish; you have (\d+)\.$'), (m) => 'Det koster ${m[1]} fisk; du har ${m[2]}.'),
  (RegExp(r'^The friendly robber leaves players with (\d+) points or fewer alone\.$'),
      (m) => 'Den snille røveren lar spillere med ${m[1]} poeng eller færre være i fred.'),
  (RegExp(r'^The game supports 2 to (\d+) players\.$'), (m) => 'Spillet er for 2 til ${m[1]} spillere.'),
];
