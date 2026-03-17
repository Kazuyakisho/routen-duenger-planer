import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../models/customer.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(customersProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Kunden', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.card,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline, color: AppColors.danger),
            onPressed: () => _confirmDeleteAll(),
          ),
        ],
      ),
      body: Column(
        children: [
          // Search bar
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (v) => setState(() => _search = v.toLowerCase()),
              style: const TextStyle(color: AppColors.text),
              decoration: InputDecoration(
                hintText: 'Kunden suchen...',
                hintStyle: const TextStyle(color: AppColors.muted),
                prefixIcon: const Icon(Icons.search, color: AppColors.muted),
                filled: true,
                fillColor: AppColors.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
              ),
            ),
          ),

          // List
          Expanded(
            child: customersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator(color: AppColors.primary)),
              error: (e, _) => Center(child: Text('Fehler: $e', style: const TextStyle(color: AppColors.danger))),
              data: (customers) {
                final filtered = _search.isEmpty
                    ? customers
                    : customers.where((c) => c.name.toLowerCase().contains(_search)).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: Text(
                      _search.isEmpty ? 'Keine Kunden vorhanden' : 'Keine Treffer',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: filtered.length,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemBuilder: (ctx, i) => _customerTile(filtered[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _customerTile(Customer customer) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        title: Text(customer.name, style: const TextStyle(color: AppColors.text, fontSize: 14)),
        subtitle: Text(
          '${fmtKg(customer.demandKg)}  ·  ${customer.lat.toStringAsFixed(4)}, ${customer.lon.toStringAsFixed(4)}',
          style: const TextStyle(color: AppColors.muted, fontSize: 11),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (customer.timeWindowStart > 0 || customer.timeWindowEnd < 24)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${customer.timeWindowStart}-${customer.timeWindowEnd}h',
                  style: const TextStyle(color: AppColors.info, fontSize: 10),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.edit, size: 16, color: AppColors.muted),
              onPressed: () => _editCustomer(customer),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.danger),
              onPressed: () => ref.read(customersProvider.notifier).deleteCustomer(customer.id),
            ),
          ],
        ),
      ),
    );
  }

  void _editCustomer(Customer customer) {
    final nameCtl = TextEditingController(text: customer.name);
    final demandCtl = TextEditingController(text: customer.demandKg.toInt().toString());
    final latCtl = TextEditingController(text: customer.lat.toString());
    final lonCtl = TextEditingController(text: customer.lon.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('Kunde bearbeiten', style: TextStyle(color: AppColors.bright)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field(nameCtl, 'Name'),
              const SizedBox(height: 8),
              _field(demandCtl, 'Bedarf (kg)'),
              const SizedBox(height: 8),
              _field(latCtl, 'Breitengrad'),
              const SizedBox(height: 8),
              _field(lonCtl, 'Laengengrad'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen', style: TextStyle(color: AppColors.muted))),
          ElevatedButton(
            onPressed: () {
              final updated = customer.copyWith(
                name: nameCtl.text,
                demandKg: double.tryParse(demandCtl.text) ?? customer.demandKg,
                lat: double.tryParse(latCtl.text) ?? customer.lat,
                lon: double.tryParse(lonCtl.text) ?? customer.lon,
              );
              ref.read(customersProvider.notifier).updateCustomer(updated);
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Speichern', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController ctl, String label) => TextField(
    controller: ctl,
    style: const TextStyle(color: AppColors.text),
    decoration: InputDecoration(
      labelText: label, labelStyle: const TextStyle(color: AppColors.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.border)),
      filled: true, fillColor: AppColors.cardAlt,
    ),
  );

  void _confirmDeleteAll() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('Alle Kunden loeschen?', style: TextStyle(color: AppColors.bright)),
        content: const Text('Dies kann nicht rueckgaengig gemacht werden.', style: TextStyle(color: AppColors.text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen', style: TextStyle(color: AppColors.muted))),
          ElevatedButton(
            onPressed: () {
              ref.read(customersProvider.notifier).deleteAll();
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Alle loeschen', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
