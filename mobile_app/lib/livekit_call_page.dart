import 'dart:async';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

import 'api_service.dart';

class LiveKitCallPage extends StatefulWidget {
  const LiveKitCallPage({
    super.key,
    required this.call,
    required this.networkName,
  });

  final LiveKitCallCredentials call;
  final String networkName;

  @override
  State<LiveKitCallPage> createState() => _LiveKitCallPageState();
}

class _LiveKitCallPageState extends State<LiveKitCallPage> {
  Room? _room;
  EventsListener<RoomEvent>? _eventsListener;
  String? _error;
  bool _connecting = true;
  bool _leaving = false;
  bool _microphoneEnabled = true;
  bool _cameraEnabled = true;

  bool get _isVideoCall => widget.call.callType == 'video';

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      await LiveKitClient.initialize();
      final room = Room(
        roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
      );
      final listener = room.createListener();
      room.addListener(_onRoomChanged);
      listener.on<RoomDisconnectedEvent>((_) {
        if (mounted && !_leaving) {
          setState(() {
            _connecting = false;
            _error = 'La connexion à l’appel a été interrompue.';
          });
        }
      });
      _room = room;
      _eventsListener = listener;

      await room.connect(widget.call.serverUrl, widget.call.token);
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (_isVideoCall) {
        await room.localParticipant?.setCameraEnabled(true);
      }
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = null;
      });
    } on Exception catch (error) {
      debugPrint('LiveKit call connection failed: $error');
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error =
            'Impossible de rejoindre l’appel. Vérifiez votre connexion '
            'et les autorisations du micro ou de la caméra.';
      });
    }
  }

  void _onRoomChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleMicrophone() async {
    final room = _room;
    if (room == null) return;
    final enabled = !_microphoneEnabled;
    try {
      await room.localParticipant?.setMicrophoneEnabled(enabled);
      if (mounted) setState(() => _microphoneEnabled = enabled);
    } on Exception catch (error) {
      debugPrint('Could not change LiveKit microphone state: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de modifier le micro.')),
      );
    }
  }

  Future<void> _toggleCamera() async {
    final room = _room;
    if (room == null || !_isVideoCall) return;
    final enabled = !_cameraEnabled;
    try {
      await room.localParticipant?.setCameraEnabled(enabled);
      if (mounted) setState(() => _cameraEnabled = enabled);
    } on Exception catch (error) {
      debugPrint('Could not change LiveKit camera state: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de modifier la caméra.')),
      );
    }
  }

  Future<void> _leaveCall() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    await _disposeRoom();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _disposeRoom() async {
    final listener = _eventsListener;
    final room = _room;
    _eventsListener = null;
    _room = null;
    room?.removeListener(_onRoomChanged);
    await listener?.dispose();
    await room?.disconnect();
    await room?.dispose();
  }

  @override
  void dispose() {
    unawaited(_disposeRoom());
    super.dispose();
  }

  VideoTrack? _videoTrack(Participant participant) {
    for (final publication in participant.videoTrackPublications) {
      final track = publication.track;
      if (track is VideoTrack && !publication.muted) return track;
    }
    return null;
  }

  Widget _participantTile(Participant participant) {
    final track = _videoTrack(participant);
    final isLocal = participant is LocalParticipant;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (track != null && (_isVideoCall || !isLocal))
            VideoTrackRenderer(track, renderMode: VideoRenderMode.auto)
          else
            ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Center(
                child: CircleAvatar(
                  radius: 34,
                  child: Text(
                    participant.name.isEmpty
                        ? '?'
                        : participant.name.characters.first.toUpperCase(),
                    style: const TextStyle(fontSize: 24),
                  ),
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              color: Colors.black54,
              child: Text(
                '${participant.name.isEmpty ? 'Membre' : participant.name}'
                '${isLocal ? ' (vous)' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    final participants = <Participant>[
      ...[room?.localParticipant].whereType<Participant>(),
      ...?room?.remoteParticipants.values,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_isVideoCall ? 'Appel vidéo' : 'Appel vocal'),
        actions: [
          IconButton(
            tooltip: 'Quitter l’appel',
            onPressed: _leaving ? null : _leaveCall,
            icon: const Icon(Icons.call_end_rounded, color: Colors.red),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              widget.networkName,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Expanded(
            child: _connecting
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Connexion à LiveKit…'),
                      ],
                    ),
                  )
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                  )
                : participants.isEmpty
                ? const Center(child: Text('En attente des autres membres…'))
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 440,
                          childAspectRatio: 1,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                    itemCount: participants.length,
                    itemBuilder: (context, index) =>
                        _participantTile(participants[index]),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    tooltip: _microphoneEnabled
                        ? 'Couper le micro'
                        : 'Activer le micro',
                    onPressed: _connecting || _leaving
                        ? null
                        : _toggleMicrophone,
                    icon: Icon(
                      _microphoneEnabled
                          ? Icons.mic_rounded
                          : Icons.mic_off_rounded,
                    ),
                  ),
                  if (_isVideoCall) ...[
                    const SizedBox(width: 16),
                    IconButton.filledTonal(
                      tooltip: _cameraEnabled
                          ? 'Désactiver la caméra'
                          : 'Activer la caméra',
                      onPressed: _connecting || _leaving ? null : _toggleCamera,
                      icon: Icon(
                        _cameraEnabled
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                      ),
                    ),
                  ],
                  const SizedBox(width: 16),
                  IconButton.filled(
                    tooltip: 'Raccrocher',
                    onPressed: _leaving ? null : _leaveCall,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.call_end_rounded),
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
