import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/scanner/camera_scanner.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../data/models/customer.dart';
import '../../data/repositories/session.dart';

/// Most customers ever listed at once — type a phone number or email to narrow it down.
const _maxListed = 10;

/// Opens on the "Add customer" form (phone, email, optional name). Matching customers
/// drop down while typing; "Search all customers" switches to the searchable list, and
/// any customer can be edited. A customer needs a phone or an email — a name alone is
/// never saved. Only customers of the signed-in organisation are ever returned.
Future<Customer?> showCustomerPicker(BuildContext context) =>
    showDialog<Customer>(context: context, builder: (_) => const _CustomerPicker());

/// Header button used on the Sell and Direct Sale screens. Shows the attached
/// customer (tap to change, × to remove) or "Customer" when none is attached.
class CustomerHeaderButton extends StatelessWidget {
  const CustomerHeaderButton({
    super.key,
    required this.customer,
    required this.onChanged,
    this.compact = false,
    this.color,
  });

  final Customer? customer;
  final ValueChanged<Customer?> onChanged;

  /// Icon only (narrow screens).
  final bool compact;

  /// Idle colour; defaults to the app bar icon colour.
  final Color? color;

  Future<void> _open(BuildContext context) async {
    final c = await showCustomerPicker(context);
    if (c != null) onChanged(c);
  }

  @override
  Widget build(BuildContext context) {
    final base = color ?? IconTheme.of(context).color ?? Colors.white70;
    final c = customer;
    final attached = c != null;
    final fg = attached ? ZaamColors.green : base;
    final tip = attached ? 'Customer: ${c.label} — tap to change' : 'Add customer (search by phone or email)';

    final Widget button = compact
        ? IconButton(
            tooltip: tip,
            icon: Icon(attached ? Icons.person : Icons.person_outline, color: fg),
            onPressed: () => _open(context),
          )
        : Tooltip(
            message: tip,
            child: TextButton.icon(
              onPressed: () => _open(context),
              icon: Icon(attached ? Icons.person : Icons.person_outline, color: fg, size: 22),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(
                  attached ? c.label : 'Customer',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
              style: TextButton.styleFrom(
                foregroundColor: fg,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                minimumSize: const Size(0, 40),
              ),
            ),
          );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        if (attached)
          IconButton(
            tooltip: 'Remove customer',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close, size: 18, color: base),
            onPressed: () => onChanged(null),
          ),
      ],
    );
  }
}

enum _Mode { form, list }

class _CustomerPicker extends ConsumerStatefulWidget {
  const _CustomerPicker();

  @override
  ConsumerState<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends ConsumerState<_CustomerPicker> {
  _Mode _mode = _Mode.form;

  /// Where "Back" goes when leaving the edit form.
  _Mode _cameFrom = _Mode.form;

  /// Set while editing an existing customer (the form then saves changes instead of adding).
  Customer? _editing;

  bool _saving = false;
  String? _error;

  // Form fields (add / edit).
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _name = TextEditingController();
  bool _optIn = true;

  // Dropdown of matches while typing in the form.
  List<Customer> _suggestions = [];
  Timer? _suggestDebounce;
  int _suggestSeq = 0;

  // Searchable list.
  final _search = TextEditingController();
  Timer? _listDebounce;
  List<Customer> _results = [];
  bool _listLoading = false;
  bool _listLoaded = false;

  @override
  void dispose() {
    _suggestDebounce?.cancel();
    _listDebounce?.cancel();
    for (final c in [_phone, _email, _name, _search]) {
      c.dispose();
    }
    super.dispose();
  }

  // ── data ──────────────────────────────────────────────────────────────

  Future<List<Customer>> _fetch(String q) async {
    final rows = await ref.read(apiClientProvider).get('/api/pos/customers', query: {'search': q, 'limit': _maxListed}) as List;
    return rows.map((r) => Customer.fromJson(Map<String, dynamic>.from(r as Map))).take(_maxListed).toList();
  }

  String _failure(Object e, String offlineText) => (e is ApiException && e.isNetwork) ? offlineText : errorMessage(e);

  /// Called on every keystroke in the phone / email boxes (add mode only).
  void _onTyped(String value) {
    if (_editing != null) return;
    _suggestDebounce?.cancel();
    final q = value.trim();
    if (q.length < 3) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = []);
      return;
    }
    _suggestDebounce = Timer(const Duration(milliseconds: 300), () async {
      final seq = ++_suggestSeq;
      try {
        final found = await _fetch(q);
        if (!mounted || seq != _suggestSeq) return;
        setState(() => _suggestions = found);
      } catch (_) {
        // Suggestions are a convenience — typing must never be interrupted by an error.
        if (mounted && seq == _suggestSeq) setState(() => _suggestions = []);
      }
    });
  }

  Future<void> _runList(String q) async {
    setState(() {
      _listLoading = true;
      _error = null;
    });
    try {
      final found = await _fetch(q);
      if (!mounted) return;
      setState(() {
        _results = found;
        _listLoaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _failure(e, 'Customer search needs a connection.'));
    } finally {
      if (mounted) setState(() => _listLoading = false);
    }
  }

  // ── navigation between the form and the list ──────────────────────────

  void _openList() {
    final q = _phone.text.trim().isNotEmpty ? _phone.text.trim() : _email.text.trim();
    setState(() {
      _mode = _Mode.list;
      _error = null;
      _suggestions = [];
      if (q.isNotEmpty) _search.text = q;
    });
    _runList(_search.text.trim());
  }

  void _openForm() {
    // Carry what was searched into the form: an email, a phone number, or a name.
    final q = _search.text.trim();
    if (_mode == _Mode.list && q.isNotEmpty) {
      if (q.contains('@')) {
        _email.text = q;
      } else if (RegExp(r'^\+?[\d\s()-]{5,}$').hasMatch(q)) {
        _phone.text = q;
      } else if (_name.text.isEmpty) {
        _name.text = q;
      }
    }
    setState(() {
      _mode = _Mode.form;
      _editing = null;
      _error = null;
    });
  }

  void _startEdit(Customer c) {
    _cameFrom = _mode;
    _phone.text = c.phone ?? '';
    _email.text = c.email ?? '';
    _name.text = c.personName;
    setState(() {
      _editing = c;
      _mode = _Mode.form;
      _suggestions = [];
      _error = null;
    });
  }

  void _cancelEdit() {
    _phone.clear();
    _email.clear();
    _name.clear();
    setState(() {
      _editing = null;
      _mode = _cameFrom;
      _error = null;
    });
  }

  // ── add / edit ────────────────────────────────────────────────────────

  /// Returns the cleaned fields, or null after showing why they can't be saved.
  ({String? first, String? last, String? email, String? phone})? _validated() {
    final name = _name.text.trim();
    final email = _email.text.trim();
    final phone = _phone.text.trim();

    // A name on its own is not saved — we need a way to reach the customer.
    if (email.isEmpty && phone.isEmpty) {
      setState(() => _error = 'Enter a phone number or an email. A name on its own can’t be saved.');
      return null;
    }
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'That email address doesn’t look right.');
      return null;
    }
    if (phone.isNotEmpty && phone.replaceAll(RegExp(r'\D'), '').length < 6) {
      setState(() => _error = 'That phone number looks too short.');
      return null;
    }

    String? first;
    String? last;
    if (name.isNotEmpty) {
      final parts = name.split(RegExp(r'\s+'));
      first = parts.first;
      last = parts.length > 1 ? parts.sublist(1).join(' ') : null;
    }
    return (first: first, last: last, email: email.isEmpty ? null : email, phone: phone.isEmpty ? null : phone);
  }

  Future<void> _submit() async {
    final v = _validated();
    if (v == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final editing = _editing;
      final res = editing == null
          ? await api.post('/api/pos/customers', data: {
              'firstName': v.first,
              'lastName': v.last,
              'email': v.email,
              'phone': v.phone,
              'marketingOptIn': _optIn,
            })
          : await api.patch('/api/pos/customers/${editing.id}', data: {
              'firstName': v.first,
              'lastName': v.last,
              'email': v.email,
              'phone': v.phone,
            });
      if (mounted) Navigator.pop(context, Customer.fromJson(Map<String, dynamic>.from(res as Map)));
    } catch (e) {
      if (mounted) setState(() => _error = _failure(e, 'Saving a customer needs a connection.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────

  Widget _customerTile(Customer c, {required bool showStats}) {
    final theme = Theme.of(context);
    final detail = [c.phone, c.email, c.customerNumber].whereType<String>().where((s) => s.isNotEmpty && s != c.label).join(' · ');
    return ListTile(
      dense: !showStats,
      leading: CircleAvatar(radius: showStats ? 20 : 16, child: Text(c.label.isEmpty ? '?' : c.label[0].toUpperCase())),
      title: Text(c.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: detail.isEmpty ? null : Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (showStats && c.totalOrders > 0)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text('${c.totalOrders} orders\n${formatPence(toPence(c.lifetimeValue))}', textAlign: TextAlign.end, style: theme.textTheme.bodySmall),
          ),
        IconButton(tooltip: 'Edit customer', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _startEdit(c)),
      ]),
      onTap: () => Navigator.pop(context, c),
    );
  }

  Widget _form(ThemeData theme) {
    final editing = _editing != null;
    return ListView(children: [
      Text(
        editing ? 'Change the details below, then save.' : 'Add a phone number or an email (or both). Name is optional.',
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurface.withValues(alpha: 0.7)),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _phone,
        autofocus: true,
        keyboardType: TextInputType.phone,
        onChanged: _onTyped,
        decoration: const InputDecoration(labelText: 'Phone number', prefixIcon: Icon(Icons.phone_outlined)),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        onChanged: _onTyped,
        decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email_outlined)),
      ),
      if (!editing && _suggestions.isNotEmpty) ...[
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                child: Text('Existing customers — tap to use', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
              ),
              for (final c in _suggestions) _customerTile(c, showStats: false),
            ],
          ),
        ),
      ],
      const SizedBox(height: 10),
      TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name (optional)', prefixIcon: Icon(Icons.person_outline))),
      if (!editing) CheckboxListTile(value: _optIn, onChanged: (v) => setState(() => _optIn = v ?? false), title: const Text('Happy to receive offers by email'), contentPadding: EdgeInsets.zero),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
    ]);
  }

  Widget _list(ThemeData theme) {
    final searched = _search.text.trim().isNotEmpty;
    return Column(children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Search by phone number or email', prefixIcon: Icon(Icons.search)),
            onChanged: (v) {
              setState(() {});
              _listDebounce?.cancel();
              _listDebounce = Timer(const Duration(milliseconds: 350), () => _runList(v.trim()));
            },
          ),
        ),
        if (cameraScanSupported)
          IconButton(
            tooltip: 'Scan customer QR',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: () async {
              final code = await scanWithCamera(context, title: 'Scan customer QR');
              if (code == null) return;
              final c = code.toUpperCase().startsWith('CUST:') ? code.substring(5) : code;
              _search.text = c;
              _runList(c);
            },
          ),
      ]),
      if (_listLoading) const LinearProgressIndicator(),
      if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
      Expanded(
        child: (_listLoaded && !_listLoading && _error == null && _results.isEmpty)
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(searched ? 'No customer found' : 'No customers yet', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 12),
                    FilledButton.icon(onPressed: _openForm, icon: const Icon(Icons.person_add_alt), label: Text(searched ? 'Add this customer' : 'Add a customer')),
                  ],
                ),
              )
            : ListView(children: [
                for (final c in _results) _customerTile(c, showStats: true),
                if (_results.length >= _maxListed)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Showing the first $_maxListed. Type a phone number or email to find someone else.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
                    ),
                  ),
              ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = _editing != null;
    final inForm = _mode == _Mode.form;
    return AlertDialog(
      title: Text(inForm ? (editing ? 'Edit customer' : 'Add customer') : 'Customers'),
      content: SizedBox(width: 520, height: 480, child: inForm ? _form(theme) : _list(theme)),
      actions: inForm
          ? [
              if (editing)
                TextButton(onPressed: _saving ? null : _cancelEdit, child: const Text('Back'))
              else ...[
                TextButton.icon(onPressed: _saving ? null : _openList, icon: const Icon(Icons.search), label: const Text('Search all customers')),
                TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
              ],
              FilledButton(onPressed: _saving ? null : _submit, child: Text(editing ? 'Save changes' : 'Add customer')),
            ]
          : [
              TextButton.icon(onPressed: _openForm, icon: const Icon(Icons.person_add_alt), label: const Text('Add customer')),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
            ],
    );
  }
}
