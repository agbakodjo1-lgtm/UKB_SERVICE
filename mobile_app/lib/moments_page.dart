import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import 'api_service.dart';

class MomentsPage extends StatefulWidget {
  const MomentsPage({
    super.key,
    required this.api,
    required this.user,
    required this.onLogin,
  });

  final ApiService api;
  final UserSession? user;
  final VoidCallback onLogin;

  @override
  State<MomentsPage> createState() => _MomentsPageState();
}

class _MomentsPageState extends State<MomentsPage> {
  List<PublicMoment> _moments = const [];
  final Set<int> _deletingMomentIds = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMoments();
  }

  Future<void> _loadMoments() async {
    try {
      final moments = await widget.api.getPublicMoments();
      if (!mounted) return;
      setState(() {
        _moments = moments;
        _loading = false;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    }
  }

  Future<void> _compose() async {
    final user = widget.user;
    if (user == null) {
      widget.onLogin();
      return;
    }
    final published = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _MomentComposer(api: widget.api, user: user),
    );
    if (published == true && mounted) {
      await _loadMoments();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Publication partagée.')));
    }
  }

  Future<void> _deleteMoment(PublicMoment moment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer cette publication ?'),
        content: const Text(
          'Cette action supprimera le message, la photo ou la vidéo pour tout le monde.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingMomentIds.add(moment.id));
    try {
      final user = widget.user;
      if (user == null) {
        widget.onLogin();
        return;
      }
      await widget.api.deletePublicMoment(user: user, momentId: moment.id);
      if (!mounted) return;
      setState(() => _moments.removeWhere((item) => item.id == moment.id));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Publication supprimée.')));
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      await _loadMoments();
    } finally {
      if (mounted) setState(() => _deletingMomentIds.remove(moment.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Moments',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text('Partage tes souvenirs avec toute la communauté.'),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _compose,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Partager'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading && _moments.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _moments.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _loadMoments,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Réessayer'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadMoments,
                  child: _moments.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [
                            SizedBox(height: 100),
                            Icon(Icons.photo_library_outlined, size: 48),
                            SizedBox(height: 12),
                            Center(
                              child: Text(
                                'Aucun moment partagé pour le moment.',
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          itemCount: _moments.length,
                          itemBuilder: (context, index) {
                            final moment = _moments[index];
                            final canDelete = widget.user?.id == moment.userId;
                            return _MomentCard(
                              api: widget.api,
                              moment: moment,
                              isDeleting: _deletingMomentIds.contains(
                                moment.id,
                              ),
                              onDelete: canDelete
                                  ? () => _deleteMoment(moment)
                                  : null,
                            );
                          },
                        ),
                ),
        ),
      ],
    );
  }
}

class _MomentComposer extends StatefulWidget {
  const _MomentComposer({required this.api, required this.user});

  final ApiService api;
  final UserSession user;

  @override
  State<_MomentComposer> createState() => _MomentComposerState();
}

class _MomentComposerState extends State<_MomentComposer> {
  final _content = TextEditingController();
  final _picker = ImagePicker();
  XFile? _media;
  String _postType = 'TEXT';
  bool _posting = false;

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  Future<void> _pickMedia({required bool video}) async {
    try {
      final selected = video
          ? await _picker.pickVideo(source: ImageSource.gallery)
          : await _picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: 2048,
              imageQuality: 85,
            );
      if (!mounted || selected == null) return;
      setState(() {
        _media = selected;
        _postType = video ? 'VIDEO' : 'IMAGE';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Impossible de choisir le média : ${error.message ?? error.code}',
          ),
        ),
      );
    }
  }

  Future<void> _publish() async {
    final content = _content.text.trim();
    if (_postType == 'TEXT' && content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Écris un message avant de le partager.')),
      );
      return;
    }
    setState(() => _posting = true);
    try {
      await widget.api.publishPublicMoment(
        user: widget.user,
        postType: _postType,
        content: content,
        mediaPath: _media?.path,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + keyboardInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Partager un moment',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _posting ? null : () => _pickMedia(video: false),
                    icon: const Icon(Icons.photo_outlined),
                    label: const Text('Photo'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _posting ? null : () => _pickMedia(video: true),
                    icon: const Icon(Icons.videocam_outlined),
                    label: const Text('Vidéo'),
                  ),
                ),
              ],
            ),
            if (_media != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.attach_file_rounded, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _media!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Retirer le média',
                    onPressed: _posting
                        ? null
                        : () => setState(() {
                            _media = null;
                            _postType = 'TEXT';
                          }),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _content,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: _postType == 'TEXT'
                    ? 'Ton message'
                    : 'Texte sous la photo ou la vidéo (facultatif)',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _posting ? null : _publish,
              icon: _posting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.share_rounded),
              label: Text(_posting ? 'Publication…' : 'Partager avec tous'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MomentCard extends StatelessWidget {
  const _MomentCard({
    required this.api,
    required this.moment,
    required this.isDeleting,
    required this.onDelete,
  });

  final ApiService api;
  final PublicMoment moment;
  final bool isDeleting;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final content = moment.content?.trim() ?? '';
    final filename = moment.mediaFilename;
    final mediaUri = filename == null || filename.isEmpty
        ? null
        : api.publicMomentMediaUri(filename);
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: CircleAvatar(
              child: Text(
                moment.authorName.isEmpty
                    ? '?'
                    : moment.authorName.characters.first.toUpperCase(),
              ),
            ),
            title: Text(moment.authorName),
            subtitle: Text(moment.createdAt),
            trailing: onDelete == null
                ? null
                : isDeleting
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    tooltip: 'Supprimer ma publication',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
          ),
          if (moment.isImage && mediaUri != null)
            Image.network(
              mediaUri.toString(),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => const _MediaError(),
            )
          else if (moment.isVideo && mediaUri != null)
            _MomentVideo(uri: mediaUri)
          else if (!moment.isImage && !moment.isVideo)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Text(
                content,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          if (content.isNotEmpty && (moment.isImage || moment.isVideo))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Text(
                content,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
        ],
      ),
    );
  }
}

class _MomentVideo extends StatefulWidget {
  const _MomentVideo({required this.uri});

  final Uri uri;

  @override
  State<_MomentVideo> createState() => _MomentVideoState();
}

class _MomentVideoState extends State<_MomentVideo> {
  late final VideoPlayerController _controller;
  Future<void>? _initialize;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(widget.uri);
    _initialize = _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _initialize,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const _MediaError();
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox(
            height: 220,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return AspectRatio(
          aspectRatio: _controller.value.aspectRatio,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(_controller),
              IconButton.filled(
                onPressed: () {
                  setState(() {
                    _controller.value.isPlaying
                        ? _controller.pause()
                        : _controller.play();
                  });
                },
                icon: Icon(
                  _controller.value.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MediaError extends StatelessWidget {
  const _MediaError();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 180,
      child: Center(child: Icon(Icons.broken_image_outlined, size: 40)),
    );
  }
}
