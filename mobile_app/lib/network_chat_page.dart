import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';

import 'api_service.dart';

class NetworkChatPage extends StatefulWidget {
  const NetworkChatPage({
    super.key,
    required this.api,
    required this.user,
    required this.networkCode,
    required this.networkName,
  });

  final ApiService api;
  final UserSession user;
  final String networkCode;
  final String networkName;

  @override
  State<NetworkChatPage> createState() => _NetworkChatPageState();
}

class _NetworkChatPageState extends State<NetworkChatPage> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  final _recordingStopwatch = Stopwatch();
  List<NetworkMessage> _messages = [];
  Timer? _pollTimer;
  Timer? _recordingTimer;
  bool _loading = true;
  bool _sending = false;
  bool _recording = false;
  bool _polling = false;
  String? _pendingVoicePath;
  int? _pendingVoiceDurationSeconds;
  Duration _recordingElapsed = Duration.zero;
  int? _playingMessageId;
  String? _error;
  final Map<int, bool> _deletedForEveryone = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadMessages());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_loadMessages()),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _recordingTimer?.cancel();
    if (_recording) unawaited(_recorder.cancel());
    final pendingPath = _pendingVoicePath;
    if (pendingPath != null && !_sending) {
      unawaited(_deleteTemporaryVoiceFile(pendingPath));
    }
    _messageController.dispose();
    _scrollController.dispose();
    unawaited(_recorder.dispose());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _loadMessages() async {
    if (_polling) return;
    _polling = true;
    try {
      final messages = await widget.api.getNetworkMessages(
        user: widget.user,
        networkCode: widget.networkCode,
      );
      if (!mounted) return;
      final hasNewMessages =
          messages.length != _messages.length ||
          (messages.isNotEmpty &&
              _messages.isNotEmpty &&
              messages.last.id != _messages.last.id);
      setState(() {
        _messages = messages;
        _loading = false;
        _error = null;
      });
      if (hasNewMessages || _messages.isEmpty) _scrollToBottom();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    } finally {
      _polling = false;
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendText() async {
    final content = _messageController.text.trim();
    if (content.isEmpty ||
        _sending ||
        _recording ||
        _pendingVoicePath != null) {
      return;
    }
    setState(() => _sending = true);
    try {
      await widget.api.sendNetworkTextMessage(
        user: widget.user,
        networkCode: widget.networkCode,
        content: content,
      );
      _messageController.clear();
      await _loadMessages();
    } on ApiException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleRecording() async {
    if (_recording) {
      await _finishRecording();
      return;
    }
    if (_pendingVoicePath != null) return;

    try {
      if (!await _recorder.hasPermission()) {
        _showError('Autorise le microphone pour enregistrer un vocal.');
        return;
      }
      final filename = 'ukb_voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
      final path =
          '${Directory.systemTemp.path}${Platform.pathSeparator}$filename';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: path,
      );
      if (!mounted) return;
      _recordingStopwatch
        ..reset()
        ..start();
      setState(() {
        _recording = true;
        _recordingElapsed = Duration.zero;
      });
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording) return;
        setState(() => _recordingElapsed = _recordingStopwatch.elapsed);
      });
    } on PlatformException catch (error) {
      _showError('Impossible de démarrer le microphone : ${error.message}');
    }
  }

  Future<void> _finishRecording() async {
    if (!_recording || _sending) return;
    _recordingTimer?.cancel();
    _recordingStopwatch.stop();
    final durationSeconds = _recordingStopwatch.elapsed.inSeconds;
    final String? path;
    try {
      path = await _recorder.stop();
    } on PlatformException catch (error) {
      if (mounted) setState(() => _recording = false);
      _showError('Impossible de terminer l’enregistrement : ${error.message}');
      return;
    }
    if (mounted) {
      setState(() {
        _recording = false;
        _pendingVoicePath = path;
        _pendingVoiceDurationSeconds = durationSeconds;
        _recordingElapsed = _recordingStopwatch.elapsed;
      });
    } else if (path != null) {
      await _deleteTemporaryVoiceFile(path);
      return;
    }
    if (path == null) {
      _showError('Aucun enregistrement vocal n’a été créé.');
      return;
    }
  }

  Future<void> _sendPendingVoice() async {
    final path = _pendingVoicePath;
    if (path == null || _sending || _recording) return;
    setState(() => _sending = true);
    try {
      await widget.api.sendNetworkVoiceMessage(
        user: widget.user,
        networkCode: widget.networkCode,
        audioPath: path,
        durationSeconds: _pendingVoiceDurationSeconds ?? 0,
      );
      await _deleteTemporaryVoiceFile(path);
      if (!mounted) return;
      setState(() {
        _pendingVoicePath = null;
        _pendingVoiceDurationSeconds = null;
      });
      await _loadMessages();
    } on ApiException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _discardPendingVoice() async {
    final path = _pendingVoicePath;
    if (path == null || _sending) return;
    setState(() {
      _pendingVoicePath = null;
      _pendingVoiceDurationSeconds = null;
    });
    await _deleteTemporaryVoiceFile(path);
  }

  String _formatDuration(int seconds) {
    final duration = Duration(seconds: seconds);
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final remainingSeconds = duration.inSeconds.remainder(60);
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${twoDigits(minutes)}:${twoDigits(remainingSeconds)}'
        : '${duration.inMinutes}:${twoDigits(remainingSeconds)}';
  }

  String _formatSentTime(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    return '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _deleteTemporaryVoiceFile(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException catch (error) {
      debugPrint('Could not delete temporary voice recording: $error');
    }
  }

  Future<bool?> _confirmMessageDismiss(NetworkMessage message) async {
    try {
      _deletedForEveryone[message.id] = await widget.api.deleteNetworkMessage(
        user: widget.user,
        messageId: message.id,
      );
      return true;
    } on ApiException catch (error) {
      _showError(error.message);
      return false;
    }
  }

  void _onMessageDismissed(NetworkMessage message) {
    final deletedForEveryone = _deletedForEveryone.remove(message.id) ?? false;
    setState(() => _messages.removeWhere((item) => item.id == message.id));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deletedForEveryone
              ? 'Message supprimé pour tous.'
              : 'Message masqué uniquement pour vous.',
        ),
      ),
    );
  }

  Future<void> _playMessage(NetworkMessage message) async {
    if (_playingMessageId == message.id) {
      await _player.stop();
      if (mounted) setState(() => _playingMessageId = null);
      return;
    }

    final filename = message.audioFilename;
    if (filename == null || filename.isEmpty) return;
    try {
      final bytes = await widget.api.downloadNetworkVoiceMessage(
        user: widget.user,
        networkCode: widget.networkCode,
        filename: filename,
      );
      if (!mounted) return;
      setState(() => _playingMessageId = message.id);
      final playbackComplete = _player.onPlayerComplete.first;
      await _player.play(BytesSource(bytes, mimeType: 'audio/mp4'));
      await playbackComplete;
    } on ApiException catch (error) {
      _showError(error.message);
    } on PlatformException catch (error) {
      _showError('Impossible de lire le vocal : ${error.message}');
    } finally {
      if (mounted) setState(() => _playingMessageId = null);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Discussion • ${widget.networkName}')),
      body: Column(
        children: [
          Expanded(
            child: _loading && _messages.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _messages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(_error!, textAlign: TextAlign.center),
                        ),
                        TextButton(
                          onPressed: _loadMessages,
                          child: const Text('Réessayer'),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[index];
                      final mine = message.userId == widget.user.id;
                      return Dismissible(
                        key: ValueKey('network-message-${message.id}'),
                        direction: DismissDirection.horizontal,
                        confirmDismiss: (_) => _confirmMessageDismiss(message),
                        onDismissed: (_) => _onMessageDismissed(message),
                        background: const _DeleteMessageBackground(
                          alignment: Alignment.centerLeft,
                        ),
                        secondaryBackground: const _DeleteMessageBackground(
                          alignment: Alignment.centerRight,
                        ),
                        child: Align(
                          alignment: mine
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                            ),
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: mine
                                  ? Theme.of(
                                      context,
                                    ).colorScheme.primaryContainer
                                  : Theme.of(context).colorScheme.surface,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!mine)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      message.senderName,
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.primary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                if (message.isAudio)
                                  TextButton.icon(
                                    onPressed: () => _playMessage(message),
                                    icon: Icon(
                                      _playingMessageId == message.id
                                          ? Icons.stop_circle_outlined
                                          : Icons.play_circle_outline_rounded,
                                    ),
                                    label: Text(
                                      _playingMessageId == message.id
                                          ? 'Lecture…'
                                          : message.durationSeconds == null
                                          ? 'Écouter le vocal'
                                          : 'Écouter le vocal • ${_formatDuration(message.durationSeconds!)}',
                                    ),
                                  )
                                else
                                  Text(message.content ?? ''),
                                const SizedBox(height: 4),
                                Text(
                                  _formatSentTime(message.createdAt),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_error != null && _messages.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                'Actualisation impossible : $_error',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  if (_pendingVoicePath != null)
                    IconButton(
                      tooltip: 'Annuler le vocal',
                      onPressed: _sending ? null : _discardPendingVoice,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  IconButton.filledTonal(
                    tooltip: _recording
                        ? 'Terminer l’enregistrement'
                        : 'Enregistrer un vocal',
                    onPressed: _sending || _pendingVoicePath != null
                        ? null
                        : _toggleRecording,
                    icon: Icon(
                      _recording ? Icons.stop_rounded : Icons.mic_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      readOnly: _recording || _pendingVoicePath != null,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: _recording
                            ? 'Enregistrement • ${_formatDuration(_recordingElapsed.inSeconds)}'
                            : _pendingVoicePath != null
                            ? 'Vocal prêt • ${_formatDuration(_pendingVoiceDurationSeconds ?? 0)}'
                            : 'Écrire un message',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                      onSubmitted: (_) {
                        if (_pendingVoicePath == null) unawaited(_sendText());
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Envoyer',
                    onPressed: _sending || _recording
                        ? null
                        : _pendingVoicePath == null
                        ? _sendText
                        : _sendPendingVoice,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeleteMessageBackground extends StatelessWidget {
  const _DeleteMessageBackground({required this.alignment});

  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Icon(
        Icons.delete_outline_rounded,
        color: Theme.of(context).colorScheme.onErrorContainer,
      ),
    );
  }
}
