import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'api_service.dart';

class SportsCouponComposerPage extends StatefulWidget {
  const SportsCouponComposerPage({
    super.key,
    required this.api,
    required this.user,
    required this.picks,
    required this.onPicksChanged,
    required this.onPublished,
  });

  final ApiService api;
  final UserSession user;
  final List<SportsCouponPick> picks;
  final ValueChanged<List<SportsCouponPick>> onPicksChanged;
  final VoidCallback onPublished;

  @override
  State<SportsCouponComposerPage> createState() =>
      _SportsCouponComposerPageState();
}

class _SportsCouponComposerPageState extends State<SportsCouponComposerPage> {
  final _titleController = TextEditingController();
  final _priceController = TextEditingController(text: 'Gratuit');
  late final List<SportsCouponPick> _picks;
  List<CommunityNetwork> _ownedNetworks = const [];
  String _networkCode = '';
  String? _networkError;
  bool _loadingNetworks = true;
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    _picks = List.of(widget.picks);
    _titleController.text = 'Pronostics • ${_picks.length} match(s)';
    _loadNetworks();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  double get _combinedOdds => calculateCombinedSportsOdds(_picks);

  Future<void> _loadNetworks() async {
    setState(() {
      _loadingNetworks = true;
      _networkError = null;
    });
    try {
      final networks = await widget.api.getNetworks(user: widget.user);
      if (!mounted) return;
      setState(() {
        _ownedNetworks = networks.where((network) => network.isOwner).toList();
        _loadingNetworks = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _networkError = error.message;
        _loadingNetworks = false;
      });
    }
  }

  void _removePick(SportsCouponPick pick) {
    setState(() => _picks.removeWhere((item) => item.matchId == pick.matchId));
    widget.onPicksChanged(List.unmodifiable(_picks));
  }

  Future<String> _createCouponPreviewFile() async {
    const width = 1000;
    final visiblePicks = _picks.take(18).toList();
    final height =
        420 + visiblePicks.length * 120 + (_picks.length > 18 ? 70 : 0);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final background = ui.Paint()..color = const Color(0xFFF4F7FA);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      background,
    );
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(24, 24, width - 48, height - 48),
        const ui.Radius.circular(28),
      ),
      ui.Paint()..color = Colors.white,
    );
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(24, 24, width - 48, 158),
        const ui.Radius.circular(28),
      ),
      ui.Paint()..color = const Color(0xFF0B2A58),
    );

    double drawText(
      String text,
      double top, {
      double fontSize = 34,
      Color color = const Color(0xFF1B2B3B),
      FontWeight weight = FontWeight.w500,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            color: color,
            fontWeight: weight,
          ),
        ),
        maxLines: 2,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - 112);
      painter.paint(canvas, ui.Offset(56, top));
      return painter.height;
    }

    drawText(
      'UKB SERVICE • MES COUPONS',
      52,
      fontSize: 44,
      color: Colors.white,
      weight: FontWeight.w800,
    );
    drawText(
      'Bookmaker : ${_picks.first.bookmaker}',
      112,
      fontSize: 26,
      color: const Color(0xFFDCE8F7),
    );

    var top = 210.0;
    for (final pick in visiblePicks) {
      final card = ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(46, top - 8, width - 92, 102),
        const ui.Radius.circular(18),
      );
      canvas.drawRRect(card, ui.Paint()..color = const Color(0xFFF4F7FA));
      drawText(
        pick.matchLabel,
        top,
        fontSize: 28,
        color: const Color(0xFF0B2A58),
        weight: FontWeight.w700,
      );
      drawText(
        '${pick.market} : ${pick.selection}   •   ${pick.odds.toStringAsFixed(2)}',
        top + 42,
        fontSize: 23,
      );
      top += 120;
    }
    if (_picks.length > visiblePicks.length) {
      drawText(
        'Et ${_picks.length - visiblePicks.length} autre(s) match(s)',
        top,
      );
      top += 55;
    }
    canvas.drawLine(
      ui.Offset(56, height - 130),
      ui.Offset(width - 56, height - 130),
      ui.Paint()
        ..color = const Color(0xFFDEE5EC)
        ..strokeWidth = 3,
    );
    drawText(
      'COTE COMBINEE : ${_combinedOdds.toStringAsFixed(2)}',
      height - 105,
      fontSize: 34,
      color: const Color(0xFF13883B),
      weight: FontWeight.w800,
    );

    final image = await recorder.endRecording().toImage(width, height);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) {
      throw const FileSystemException(
        'Impossible de créer l’aperçu du coupon.',
      );
    }
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'ukb_coupon_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    return file.path;
  }

  Future<void> _publish() async {
    if (_publishing || _picks.isEmpty) return;
    final title = _titleController.text.trim();
    final price = _priceController.text.trim();
    if (title.isEmpty || price.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Renseigne le titre et le prix du coupon.'),
        ),
      );
      return;
    }
    final bookmaker = _picks.first.bookmaker;
    if (_picks.any((pick) => pick.bookmaker != bookmaker)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Toutes les sélections doivent utiliser le même bookmaker.',
          ),
        ),
      );
      return;
    }

    setState(() => _publishing = true);
    String? previewPath;
    try {
      previewPath = await _createCouponPreviewFile();
      final matchDetails = _picks
          .map(
            (pick) =>
                '${pick.matchLabel} — ${pick.market} : ${pick.selection} '
                '(${pick.odds.toStringAsFixed(2)})',
          )
          .join('\n');
      await widget.api.publishCoupon(
        user: widget.user,
        title: title,
        sport: 'Football',
        bookingCode: 'UKB-${DateTime.now().millisecondsSinceEpoch}',
        bookmaker: bookmaker,
        odds: _combinedOdds,
        price: price,
        matchDetails: matchDetails,
        description: 'Sélections composées dans Ukb Service.',
        imagePath: previewPath,
        networkCode: _networkCode.isEmpty ? null : _networkCode,
      );
      if (!mounted) return;
      widget.onPublished();
      Navigator.of(context).pop();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on FileSystemException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible de préparer le coupon : ${error.message}'),
        ),
      );
    } finally {
      final path = previewPath;
      if (path != null) {
        try {
          await File(path).delete();
        } on FileSystemException catch (error) {
          debugPrint('Unable to remove temporary sports coupon image: $error');
        }
      }
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mes coupons')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
        children: [
          Text(
            '${_picks.length} match(s) sélectionné(s)',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (_picks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Text('Retourne aux matchs pour choisir une option.'),
            )
          else
            for (final pick in List<SportsCouponPick>.of(_picks))
              Card(
                margin: const EdgeInsets.only(top: 10),
                child: ListTile(
                  title: Text(
                    pick.matchLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${pick.market} • ${pick.selection}\n'
                    '${pick.bookmaker} • cote ${pick.odds.toStringAsFixed(2)}',
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    tooltip: 'Retirer ce match',
                    onPressed: _publishing ? null : () => _removePick(pick),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ),
              ),
          if (_picks.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Cote combinée',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      _combinedOdds.toStringAsFixed(2),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Nom du coupon',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _priceController,
              decoration: const InputDecoration(
                labelText: 'Prix affiché',
                hintText: 'Gratuit ou montant en FCFA',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _networkCode,
              decoration: const InputDecoration(
                labelText: 'Où publier ?',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Mes coupons (visible à tous)'),
                ),
                ..._ownedNetworks.map(
                  (network) => DropdownMenuItem(
                    value: network.code,
                    child: Text('Réseau : ${network.name}'),
                  ),
                ),
              ],
              onChanged: _publishing
                  ? null
                  : (value) => setState(() => _networkCode = value ?? ''),
            ),
            if (_loadingNetworks)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(),
              ),
            if (_networkError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Impossible de charger tes réseaux : $_networkError',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Réessayer',
                      onPressed: _loadNetworks,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _publishing ? null : _publish,
              icon: _publishing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.publish_rounded),
              label: Text(_publishing ? 'Publication…' : 'Publier le coupon'),
            ),
          ],
        ],
      ),
    );
  }
}
