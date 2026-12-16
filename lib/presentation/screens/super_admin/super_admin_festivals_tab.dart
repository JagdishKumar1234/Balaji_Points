import 'package:balaji_points/services/festival/festival_service.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class SuperAdminFestivalsTab extends StatefulWidget {
  const SuperAdminFestivalsTab({super.key});

  @override
  State<SuperAdminFestivalsTab> createState() => _SuperAdminFestivalsTabState();
}

class _SuperAdminFestivalsTabState extends State<SuperAdminFestivalsTab> {
  final FestivalService _service = FestivalService();
  late int _year;
  bool _loading = true;
  bool _saving = false;
  bool _publishing = false;
  bool _syncing = false;
  String? _error;
  String _status = 'draft';
  List<FestivalCatalogItem> _catalog = const [];
  Map<String, FestivalDateChoice> _dates = {};
  Map<String, FestivalDateChoice> _savedDates = {};

  int get _currentIndiaYear =>
      int.parse(FestivalService.indiaDateKey().substring(0, 4));

  @override
  void initState() {
    super.initState();
    _year = _currentIndiaYear;
    _loadDraft();
  }

  bool get _hasUnsavedChanges {
    if (_dates.length != _savedDates.length) return true;
    for (final entry in _dates.entries) {
      final saved = _savedDates[entry.key];
      final current = entry.value;
      if (saved == null ||
          saved.date != current.date ||
          saved.skipped != current.skipped ||
          saved.reason != current.reason) {
        return true;
      }
    }
    return false;
  }

  int get _unresolvedCount =>
      _catalog.where((item) => item.isAnnual).where((item) {
        final choice = _dates[item.id];
        return choice == null || (choice.date == null && !choice.skipped);
      }).length;

  Future<void> _loadDraft() async {
    setState(() {
      _loading = true;
      _error = null;
      _catalog = const [];
    });
    try {
      final draft = await _service.getDraft(_year);
      if (!mounted) return;
      final dates = {
        for (final item in draft.catalog.where((item) => item.isAnnual))
          item.id: draft.dates[item.id] ?? const FestivalDateChoice(),
      };
      setState(() {
        _catalog = draft.catalog;
        _dates = dates;
        _savedDates = Map.of(dates);
        _status = draft.status;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _catalog = const [];
        _dates = {};
        _savedDates = {};
        _loading = false;
      });
    }
  }

  Future<void> _changeYear(int year) async {
    if (year == _year) return;
    if (_hasUnsavedChanges) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard unsaved dates?'),
          content: const Text('Save this draft before changing the year.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() => _year = year);
    await _loadDraft();
  }

  Future<void> _saveDraft() async {
    if (_catalog.isEmpty || _error != null) return;
    setState(() => _saving = true);
    try {
      await _service.saveDraft(year: _year, dates: _dates);
      if (!mounted) return;
      setState(() {
        _savedDates = Map.of(_dates);
        _status = 'draft';
        _saving = false;
      });
      _showMessage('Draft saved.');
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('Could not save draft: $error');
    }
  }

  Future<void> _publish() async {
    if (_catalog.isEmpty || _error != null || _unresolvedCount > 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Publish $_year festival calendar?'),
        content: const Text(
          'This makes the calendar visible to members and schedules '
          'festival greetings. Check every annual date before publishing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Publish'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _publishing = true);
    try {
      if (_hasUnsavedChanges) {
        await _service.saveDraft(year: _year, dates: _dates);
      }
      await _service.publishCalendar(_year);
      if (!mounted) return;
      setState(() {
        _savedDates = Map.of(_dates);
        _status = 'published';
        _publishing = false;
      });
      _showMessage('Calendar published.');
    } catch (error) {
      if (!mounted) return;
      setState(() => _publishing = false);
      _showMessage('Could not publish calendar: $error');
    }
  }

  Future<void> _syncTopic() async {
    setState(() => _syncing = true);
    try {
      final count = await _service.syncExistingDeviceTokens();
      if (!mounted) return;
      setState(() => _syncing = false);
      _showMessage('Subscribed $count existing devices to festival alerts.');
    } catch (error) {
      if (!mounted) return;
      setState(() => _syncing = false);
      _showMessage('Could not sync device tokens: $error');
    }
  }

  Future<void> _pickDate(FestivalCatalogItem item) async {
    final current = _dates[item.id]?.date;
    final selected = await showDatePicker(
      context: context,
      initialDate: current == null
          ? DateTime(_year, 1, 1)
          : DateTime.parse(current),
      firstDate: DateTime(_year, 1, 1),
      lastDate: DateTime(_year, 12, 31),
      helpText: 'Choose ${item.nameEn} date',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _dates[item.id] = FestivalDateChoice(
        date: DateFormat('yyyy-MM-dd').format(selected),
      );
    });
  }

  Future<void> _markSkipped(FestivalCatalogItem item) async {
    final controller = TextEditingController(
      text: _dates[item.id]?.reason ?? '',
    );
    final formKey = GlobalKey<FormState>();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Skip ${item.nameEn} for $_year?'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            maxLength: 160,
            validator: (value) => value == null || value.trim().isEmpty
                ? 'A reason is required'
                : null,
            decoration: const InputDecoration(
              labelText: 'Reason (required)',
              hintText: 'For example: date not observed this year',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: const Text('Skip'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || !mounted) return;
    setState(() {
      _dates[item.id] = FestivalDateChoice(skipped: true, reason: reason);
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _formattedDate(String? date) {
    if (date == null) return '';
    return DateFormat.yMMMd().format(DateTime.parse(date));
  }

  @override
  Widget build(BuildContext context) {
    final annualCount = _catalog.where((item) => item.isAnnual).length;
    final busy = _saving || _publishing;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Festival calendar',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      DropdownButton<int>(
                        value: _year,
                        onChanged: _loading || busy
                            ? null
                            : (year) {
                                if (year != null) _changeYear(year);
                              },
                        items: [
                          for (
                            var year = _currentIndiaYear - 1;
                            year <= _currentIndiaYear + 3;
                            year++
                          )
                            DropdownMenuItem(value: year, child: Text('$year')),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$_status · ${_catalog.length} occasions · '
                    '$_unresolvedCount annual dates to review',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _syncing ? null : _syncTopic,
                    icon: _syncing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.notifications_active_outlined),
                    label: const Text('Sync existing devices once'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'New device tokens enroll automatically. Run this once '
                    'after deploying the festival functions.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _loadDraft,
                        child: const Text('Retry'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(36),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (annualCount > 0) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
                child: Text(
                  'Annual dates needing review',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              for (final item in _catalog.where((item) => item.isAnnual))
                _annualDateCard(item),
            ],
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
              child: Text(
                'Calendar dates',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            for (final item in _catalog.where((item) => !item.isAnnual))
              Card(
                child: ListTile(
                  leading: const Icon(Icons.event_available_outlined),
                  title: Text(item.nameEn),
                  subtitle: Text(item.nameTa),
                  trailing: Text(_formattedDate(item.automaticDate)),
                ),
              ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed:
                      _error != null ||
                          _catalog.isEmpty ||
                          _saving ||
                          _publishing
                      ? null
                      : _saveDraft,
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('Save draft'),
                ),
                FilledButton.icon(
                  onPressed:
                      _error != null ||
                          _catalog.isEmpty ||
                          _unresolvedCount > 0 ||
                          busy
                      ? null
                      : _publish,
                  icon: _publishing
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.publish_rounded),
                  label: const Text('Publish calendar'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _annualDateCard(FestivalCatalogItem item) {
    final choice = _dates[item.id] ?? const FestivalDateChoice();
    final subtitle = choice.date != null
        ? _formattedDate(choice.date)
        : choice.skipped
        ? 'Skipped: ${choice.reason}'
        : 'Date not confirmed';
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            ListTile(
              title: Text(item.nameEn),
              subtitle: Text('${item.nameTa}\n$subtitle'),
              isThreeLine: true,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _loading || _saving || _publishing
                        ? null
                        : () => _pickDate(item),
                    icon: const Icon(Icons.calendar_month_rounded, size: 18),
                    label: Text(choice.date == null ? 'Set date' : 'Change'),
                  ),
                  TextButton.icon(
                    onPressed: _loading || _saving || _publishing
                        ? null
                        : () => _markSkipped(item),
                    icon: const Icon(
                      Icons.do_not_disturb_on_outlined,
                      size: 18,
                    ),
                    label: Text(choice.skipped ? 'Edit skip' : 'Skip'),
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
