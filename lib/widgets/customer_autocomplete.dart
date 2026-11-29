import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../models/customer.dart';
import '../services/pricing_service.dart';

/// Selector inteligente de clientes con autocompletado y debounce de 350 ms (§2.4).
class CustomerAutocompleteField extends StatefulWidget {
  const CustomerAutocompleteField({
    super.key,
    required this.appState,
    required this.selectedCustomer,
    required this.onSelected,
    this.required = false,
  });

  final AppState appState;
  final Customer? selectedCustomer;
  final ValueChanged<Customer?> onSelected;
  final bool required;

  @override
  State<CustomerAutocompleteField> createState() =>
      _CustomerAutocompleteFieldState();
}

class _CustomerAutocompleteFieldState extends State<CustomerAutocompleteField> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  List<Customer> _suggestions = [];
  bool _showSuggestions = false;

  @override
  void initState() {
    super.initState();
    if (widget.selectedCustomer != null) {
      _controller.text = widget.selectedCustomer!.name;
    }
  }

  @override
  void didUpdateWidget(covariant CustomerAutocompleteField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedCustomer?.id != oldWidget.selectedCustomer?.id) {
      _controller.text = widget.selectedCustomer?.name ?? '';
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    if (widget.selectedCustomer != null &&
        value.trim() != widget.selectedCustomer!.name) {
      widget.onSelected(null);
    }

    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final trimmed = value.trim();
      setState(() {
        _suggestions = widget.appState.searchCustomers(trimmed);
        _showSuggestions = trimmed.isNotEmpty;
      });
    });
  }

  Future<void> _createQuickCustomer(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final created = await widget.appState.upsertCustomer(name: trimmed);
    if (!mounted) return;
    setState(() {
      _controller.text = created.name;
      _showSuggestions = false;
    });
    widget.onSelected(created);
  }

  @override
  Widget build(BuildContext context) {
    final query = _controller.text.trim();
    final exactMatch = _suggestions.any(
      (c) => c.name.toLowerCase() == query.toLowerCase(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _controller,
          onChanged: _onQueryChanged,
          decoration: InputDecoration(
            labelText: widget.required
                ? 'Cliente (obligatorio para estados especiales)'
                : 'Cliente (opcional para venta rápida)',
            hintText: 'Escribe el nombre o teléfono...',
            prefixIcon: const Icon(Icons.person_search),
            suffixIcon: _controller.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _debounce?.cancel();
                      _controller.clear();
                      setState(() {
                        _suggestions = [];
                        _showSuggestions = false;
                      });
                      widget.onSelected(null);
                    },
                  )
                : null,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (_showSuggestions) ...[
          const SizedBox(height: 6),
          Container(
            constraints: const BoxConstraints(maxHeight: 190),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final customer in _suggestions.take(5))
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.person_outline, size: 20),
                    title: Text(
                      customer.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: customer.phone.isNotEmpty
                        ? Text(customer.phone)
                        : null,
                    trailing: _DebtBadge(
                      amountBs: widget.appState.totalDebtForCustomer(
                        customer.id,
                      ),
                    ),
                    onTap: () {
                      setState(() {
                        _controller.text = customer.name;
                        _showSuggestions = false;
                      });
                      widget.onSelected(customer);
                    },
                  ),
                if (query.isNotEmpty && !exactMatch)
                  ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.person_add_alt_1,
                      color: Color(0xFF0277BD),
                    ),
                    title: Text(
                      'Crear cliente "$query"',
                      style: const TextStyle(
                        color: Color(0xFF0277BD),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => _createQuickCustomer(query),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _DebtBadge extends StatelessWidget {
  const _DebtBadge({required this.amountBs});

  final double amountBs;

  @override
  Widget build(BuildContext context) {
    if (amountBs <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEBEE),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'Debe ${PricingService.formatBs(amountBs)}',
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: Color(0xFFC62828),
        ),
      ),
    );
  }
}
