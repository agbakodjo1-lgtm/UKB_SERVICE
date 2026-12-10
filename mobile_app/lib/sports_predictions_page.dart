import 'package:flutter/material.dart';

import 'api_service.dart';
import 'sports_coupon_composer_page.dart';

class SportsPredictionsPage extends StatefulWidget {
  const SportsPredictionsPage({
    super.key,
    required this.api,
    required this.user,
    required this.onLogin,
    required this.onPublished,
  });

  final ApiService api;
  final UserSession? user;
  final VoidCallback onLogin;
  final VoidCallback onPublished;

  @override
  State<SportsPredictionsPage> createState() => _SportsPredictionsPageState();
}

class _SportsPredictionsPageState extends State<SportsPredictionsPage> {
  TodaySportsPredictions? _result;
  String? _error;
  bool _loading = true;
  final Map<String, SportsCouponPick> _selections = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.getTodaySportsPredictions();
      if (!mounted) return;
      setState(() {
        _result = result;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  Future<void> _openMatch(SportsMatch match) async {
    final preferredBookmaker = _selections.values.isEmpty
        ? null
        : _selections.values.first.bookmaker;
    final pick = await Navigator.of(context).push<SportsCouponPick>(
      MaterialPageRoute<SportsCouponPick>(
        builder: (context) => _SportsMatchDetailPage(
          match: match,
          preferredBookmaker: preferredBookmaker,
          existingPick: _selections[match.id],
        ),
      ),
    );
    if (!mounted || pick == null) return;
    setState(() => _selections[pick.matchId] = pick);
  }

  Future<void> _openCouponComposer() async {
    final user = widget.user;
    if (user == null) {
      widget.onLogin();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => SportsCouponComposerPage(
          api: widget.api,
          user: user,
          picks: _selections.values.toList(),
          onPicksChanged: (picks) {
            if (!mounted) return;
            setState(() {
              _selections
                ..clear()
                ..addEntries(picks.map((pick) => MapEntry(pick.matchId, pick)));
            });
          },
          onPublished: widget.onPublished,
        ),
      ),
    );
  }

  double get _combinedOdds =>
      calculateCombinedSportsOdds(_selections.values.toList());

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                Text(
                  'Nos pronostics',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text('Matchs et analyses du jour • API-Football'),
                if (_loading && result == null)
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null && result == null)
                  _PredictionLoadError(message: _error!, onRetry: _load)
                else if (result != null) ...[
                  if (result.stale || result.warnings.isNotEmpty)
                    _PredictionWarning(
                      message: result.warnings.isEmpty
                          ? 'Affichage des dernières données disponibles.'
                          : result.warnings.join(' '),
                    ),
                  if (result.cached)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Données mises en cache.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 8),
                    child: Text(
                      result.date.isEmpty
                          ? 'Matchs du jour'
                          : 'Matchs du ${result.date} • ${result.timezone}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (result.matches.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 30),
                      child: Center(
                        child: Text(
                          'Aucun match du jour fourni par la source.',
                        ),
                      ),
                    )
                  else
                    for (final match in result.matches)
                      _SportsMatchCard(
                        match: match,
                        pick: _selections[match.id],
                        onTap: () => _openMatch(match),
                      ),
                ],
              ],
            ),
          ),
        ),
        if (_selections.isNotEmpty)
          SafeArea(
            top: false,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x22000000),
                    blurRadius: 12,
                    offset: Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_selections.length} match(s) • ${_selections.values.first.bookmaker}',
                          style: Theme.of(context).textTheme.labelLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Cote combinée : ${_combinedOdds.toStringAsFixed(2)}',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const ValueKey('open-sports-coupon'),
                    onPressed: _openCouponComposer,
                    icon: const Icon(Icons.receipt_long_rounded),
                    label: const Text('Mes coupons'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SportsMatchCard extends StatelessWidget {
  const _SportsMatchCard({
    required this.match,
    required this.pick,
    required this.onTap,
  });

  final SportsMatch match;
  final SportsCouponPick? pick;
  final VoidCallback onTap;

  String _kickoffTime(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    return '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final leagueLabel = [
      if (match.league.isNotEmpty) match.league,
      if (match.leagueCountry.isNotEmpty) match.leagueCountry,
    ].join(' • ');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      leagueLabel.isEmpty ? 'Football' : leagueLabel,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  Text(
                    _kickoffTime(match.kickoff),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _TeamIdentity(
                      name: match.homeTeam,
                      logo: match.homeLogo,
                      alignment: CrossAxisAlignment.start,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      'VS',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Expanded(
                    child: _TeamIdentity(
                      name: match.awayTeam,
                      logo: match.awayLogo,
                      alignment: CrossAxisAlignment.end,
                    ),
                  ),
                ],
              ),
              if (pick != null) ...[
                const Divider(height: 24),
                Text(
                  '${pick!.market}: ${pick!.selection}  •  ${pick!.odds.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onTap,
                  icon: Icon(
                    pick == null
                        ? Icons.add_circle_outline_rounded
                        : Icons.edit_outlined,
                  ),
                  label: Text(
                    pick == null ? 'Créer un coupon' : 'Modifier le choix',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeamIdentity extends StatelessWidget {
  const _TeamIdentity({
    required this.name,
    required this.logo,
    required this.alignment,
  });

  final String name;
  final String logo;
  final CrossAxisAlignment alignment;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: alignment,
      children: [
        if (logo.startsWith('https://'))
          Image.network(
            logo,
            width: 42,
            height: 42,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.sports_soccer_rounded, size: 36),
          )
        else
          const SizedBox(
            height: 42,
            child: Icon(Icons.sports_soccer_rounded, size: 36),
          ),
        const SizedBox(height: 5),
        Text(
          name,
          textAlign: alignment == CrossAxisAlignment.end
              ? TextAlign.right
              : TextAlign.left,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _SportsMatchDetailPage extends StatefulWidget {
  const _SportsMatchDetailPage({
    required this.match,
    required this.preferredBookmaker,
    required this.existingPick,
  });

  final SportsMatch match;
  final String? preferredBookmaker;
  final SportsCouponPick? existingPick;

  @override
  State<_SportsMatchDetailPage> createState() => _SportsMatchDetailPageState();
}

class _SportsMatchDetailPageState extends State<_SportsMatchDetailPage> {
  late String? _bookmaker;
  String? _market;
  String? _selection;
  double? _odds;

  @override
  void initState() {
    super.initState();
    final availableBookmakers = widget.match.bookmakerOdds
        .map((item) => item.bookmaker)
        .where((name) => name.isNotEmpty)
        .toList();
    _bookmaker = widget.preferredBookmaker != null
        ? (availableBookmakers.contains(widget.preferredBookmaker)
              ? widget.preferredBookmaker
              : null)
        : availableBookmakers.isEmpty
        ? null
        : availableBookmakers.first;
    final existing = widget.existingPick;
    if (existing != null && existing.bookmaker == _bookmaker) {
      _market = existing.market;
      _selection = existing.selection;
      _odds = existing.odds;
    }
  }

  SportsBookmakerOdds? get _selectedBookmaker {
    for (final bookmaker in widget.match.bookmakerOdds) {
      if (bookmaker.bookmaker == _bookmaker) return bookmaker;
    }
    return null;
  }

  void _select(SportsOddsMarket market, SportsOddsOption option) {
    setState(() {
      _market = market.name;
      _selection = option.name;
      _odds = option.odds;
    });
  }

  void _addSelection() {
    final odds = _odds;
    final market = _market;
    final selection = _selection;
    final bookmaker = _bookmaker;
    if (odds == null ||
        market == null ||
        selection == null ||
        bookmaker == null) {
      return;
    }
    final match = widget.match;
    final pick = SportsCouponPick(
      matchId: match.id,
      matchLabel: '${match.homeTeam} vs ${match.awayTeam}',
      league: match.league,
      kickoff: match.kickoff,
      bookmaker: bookmaker,
      market: market,
      selection: selection,
      odds: odds,
    );
    Navigator.of(context).pop(pick);
  }

  @override
  Widget build(BuildContext context) {
    final match = widget.match;
    final selectedBookmaker = _selectedBookmaker;
    return Scaffold(
      appBar: AppBar(title: const Text('Mes coupons')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
        children: [
          Text(
            '${match.homeTeam} vs ${match.awayTeam}',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          _EventInformation(match: match),
          const SizedBox(height: 18),
          Text(
            'Analyses probables',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (match.predictions.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('Aucune analyse disponible pour ce match.'),
              ),
            )
          else
            for (final prediction in match.predictions)
              _PredictionAnalysisCard(prediction: prediction),
          const SizedBox(height: 18),
          Text(
            'Choisis une seule option pour ce match',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (widget.preferredBookmaker != null && _bookmaker == null)
            _NoOddsMessage(
              message:
                  'Les cotes de ${widget.preferredBookmaker} ne sont pas disponibles pour ce match. Retire les autres choix du coupon pour sélectionner un autre bookmaker.',
            )
          else if (match.bookmakerOdds.isEmpty)
            const _NoOddsMessage(
              message:
                  'Aucune cote bookmaker disponible. Les cotes ne sont pas inventées; vérifie l’accès aux cotes dans le forfait API-Football.',
            )
          else ...[
            if (widget.preferredBookmaker == null)
              DropdownButtonFormField<String>(
                initialValue: _bookmaker,
                decoration: const InputDecoration(
                  labelText: 'Bookmaker pour le coupon',
                  border: OutlineInputBorder(),
                ),
                items: match.bookmakerOdds
                    .map(
                      (item) => DropdownMenuItem(
                        value: item.bookmaker,
                        child: Text(item.bookmaker),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  _bookmaker = value;
                  _market = null;
                  _selection = null;
                  _odds = null;
                }),
              )
            else
              Chip(
                avatar: const Icon(Icons.storefront_outlined, size: 18),
                label: Text('Bookmaker : ${widget.preferredBookmaker}'),
              ),
            if (selectedBookmaker != null)
              for (final market in selectedBookmaker.markets)
                Card(
                  margin: const EdgeInsets.only(top: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          market.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        RadioGroup<String>(
                          groupValue: _market == market.name
                              ? _selection
                              : null,
                          onChanged: (value) {
                            if (value == null) return;
                            final option = market.options.firstWhere(
                              (item) => item.name == value,
                            );
                            _select(market, option);
                          },
                          child: Column(
                            children: [
                              for (final option in market.options)
                                RadioListTile<String>(
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  value: option.name,
                                  title: Text(option.name),
                                  secondary: Text(
                                    option.odds.toStringAsFixed(2),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _odds == null ? null : _addSelection,
            icon: const Icon(Icons.add_shopping_cart_rounded),
            label: Text(
              _odds == null
                  ? 'Sélectionne une option'
                  : 'Ajouter à Mes coupons • ${_odds!.toStringAsFixed(2)}',
            ),
          ),
        ],
      ),
    );
  }
}

class _EventInformation extends StatelessWidget {
  const _EventInformation({required this.match});

  final SportsMatch match;

  @override
  Widget build(BuildContext context) {
    final parsedKickoff = DateTime.tryParse(match.kickoff);
    final kickoff = parsedKickoff == null
        ? match.kickoff
        : '${parsedKickoff.year.toString().padLeft(4, '0')}-'
              '${parsedKickoff.month.toString().padLeft(2, '0')}-'
              '${parsedKickoff.day.toString().padLeft(2, '0')} '
              '${parsedKickoff.hour.toString().padLeft(2, '0')}:'
              '${parsedKickoff.minute.toString().padLeft(2, '0')}';
    final details = <(String, String)>[
      ('Type de match', match.eventType),
      ('Championnat', match.league),
      ('Pays', match.leagueCountry),
      ('Journée / tour', match.leagueRound),
      ('Date et heure', kickoff),
      (
        'Stade',
        [
          match.venue,
          match.venueCity,
        ].where((part) => part.isNotEmpty).join(' • '),
      ),
      ('Statut', match.status),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            for (final (label, value) in details)
              if (value.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 105,
                        child: Text(
                          label,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          value,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _PredictionAnalysisCard extends StatelessWidget {
  const _PredictionAnalysisCard({required this.prediction});

  final SportsPrediction prediction;

  @override
  Widget build(BuildContext context) {
    final probabilities = prediction.probabilities;
    final goalLines = [
      if (prediction.expectedGoalsHome.isNotEmpty)
        'Buts domicile : ${prediction.expectedGoalsHome}',
      if (prediction.expectedGoalsAway.isNotEmpty)
        'Buts extérieur : ${prediction.expectedGoalsAway}',
      if (prediction.underOrOver.isNotEmpty)
        'Total de buts estimé : ${prediction.underOrOver}',
      if (prediction.winOrDraw.isNotEmpty)
        'Victoire ou nul : ${prediction.winOrDraw}',
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              prediction.source,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (prediction.recommendation.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  prediction.recommendation,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (probabilities.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Domicile ${probabilities['domicile']?.toStringAsFixed(1) ?? '0.0'}%'
                  ' • Nul ${probabilities['nul']?.toStringAsFixed(1) ?? '0.0'}%'
                  ' • Extérieur ${probabilities['extérieur']?.toStringAsFixed(1) ?? '0.0'}%',
                ),
              ),
            for (final line in goalLines)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(line),
              ),
          ],
        ),
      ),
    );
  }
}

class _NoOddsMessage extends StatelessWidget {
  const _NoOddsMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(padding: const EdgeInsets.all(14), child: Text(message)),
    );
  }
}

class _PredictionWarning extends StatelessWidget {
  const _PredictionWarning({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}

class _PredictionLoadError extends StatelessWidget {
  const _PredictionLoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Réessayer'),
          ),
        ],
      ),
    );
  }
}
