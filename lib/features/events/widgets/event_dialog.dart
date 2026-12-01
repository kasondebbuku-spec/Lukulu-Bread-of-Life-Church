import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/event_picture_providers.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/warning_box.dart';
import '../../../models/church_event.dart';

/// What the person filled in. [picture] is a new picture; [removePicture] means
/// the event's existing one should go; with neither, the picture stays as it is.
class EventDraft {
  const EventDraft({
    required this.title,
    required this.date,
    required this.location,
    required this.registerLink,
    this.picture,
    this.removePicture = false,
  });

  final String title;
  final DateTime date;
  final String location;
  final String registerLink;
  final Uint8List? picture;
  final bool removePicture;
}

/// Adding an event, or changing [existing] one.
Future<EventDraft?> showEventDialog(BuildContext context,
        {ChurchEvent? existing}) =>
    showDialog<EventDraft>(
      context: context,
      builder: (context) => _EventDialog(existing: existing),
    );

class _EventDialog extends ConsumerStatefulWidget {
  const _EventDialog({this.existing});

  final ChurchEvent? existing;

  @override
  ConsumerState<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends ConsumerState<_EventDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.existing?.title ?? '');
  late final _location =
      TextEditingController(text: widget.existing?.location ?? '');
  late final _link =
      TextEditingController(text: widget.existing?.registerLink ?? '');
  late DateTime _date = widget.existing?.date ?? DateTime.now();

  Uint8List? _picture;
  bool _removePicture = false;
  bool _choosing = false;
  String? _problem;

  bool get _hadPicture => widget.existing?.hasPicture == true;

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _choosePicture() async {
    setState(() {
      _choosing = true;
      _problem = null;
    });
    try {
      final picked = await ref.read(eventPicturePickerProvider)();
      if (picked != null && mounted) {
        setState(() {
          _picture = picked;
          _removePicture = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _problem = e is StateError
            ? e.message
            : 'Could not use that picture. Please try another.');
      }
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      EventDraft(
        title: _title.text.trim(),
        date: _date,
        location: _location.text.trim(),
        registerLink: ChurchEvent.cleanRegisterLink(_link.text) ?? '',
        picture: _picture,
        removePicture: _removePicture,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showing = _picture != null || (_hadPicture && !_removePicture);
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Event' : 'Change Event'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('event-title'),
                controller: _title,
                decoration: const InputDecoration(labelText: 'Event Title'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              ListTile(
                key: const Key('event-date'),
                contentPadding: EdgeInsets.zero,
                title: Text(formatDate(_date)),
                trailing: const Icon(Icons.calendar_today),
                onTap: _pickDate,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('event-location'),
                controller: _location,
                decoration:
                    const InputDecoration(labelText: 'Location (optional)'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('event-link'),
                controller: _link,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Link to register (optional)',
                  helperText:
                      'For example a Google Form, to sign up or record attendance.',
                  helperMaxLines: 2,
                  errorMaxLines: 3,
                  prefixIcon: Icon(Icons.link),
                ),
                validator: (v) {
                  final text = (v ?? '').trim();
                  if (text.isEmpty) return null;
                  if (text.toLowerCase().startsWith('http://')) {
                    return 'Use a link that starts with https://';
                  }
                  return ChurchEvent.cleanRegisterLink(text) == null
                      ? 'That does not look like a web link, such as https://forms.gle/...'
                      : null;
                },
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Picture (optional)',
                    style: Theme.of(context).textTheme.labelLarge),
              ),
              const SizedBox(height: 8),
              if (showing)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _picture != null
                      ? Image.memory(_picture!,
                          key: const Key('event-picture-preview'),
                          height: 160,
                          fit: BoxFit.cover,
                          width: double.infinity)
                      : Container(
                          key: const Key('event-picture-kept'),
                          height: 48,
                          alignment: Alignment.center,
                          color: Colors.black12,
                          child: const Text('The current picture stays.'),
                        ),
                ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('event-choose-picture'),
                    icon: const Icon(Icons.image_outlined),
                    label: Text(_choosing
                        ? 'Opening...'
                        : showing
                            ? 'Choose another picture'
                            : 'Choose a picture'),
                    onPressed: _choosing ? null : _choosePicture,
                  ),
                  if (showing)
                    TextButton(
                      key: const Key('event-remove-picture'),
                      onPressed: () => setState(() {
                        _picture = null;
                        _removePicture = _hadPicture;
                      }),
                      child: const Text('Remove'),
                    ),
                ],
              ),
              if (_problem != null) ...[
                const SizedBox(height: 8),
                WarningBox(_problem!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
            key: const Key('save-event'),
            onPressed: _save,
            child: const Text('Save')),
      ],
    );
  }
}
