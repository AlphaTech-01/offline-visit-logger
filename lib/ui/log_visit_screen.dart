import 'package:flutter/material.dart';

import '../domain/visit.dart';
import '../state/visit_controller.dart';

/// Form screen allowing a field agent to log a new shop visit locally.
class LogVisitScreen extends StatefulWidget {
  const LogVisitScreen({required this.controller, super.key});

  final VisitController controller;

  @override
  State<LogVisitScreen> createState() => _LogVisitScreenState();
}

class _LogVisitScreenState extends State<LogVisitScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shopNameController = TextEditingController();
  final _noteController = TextEditingController();

  VisitOutcome _selectedOutcome = VisitOutcome.saleMade;
  bool _isSaving = false;

  bool get _canSubmit =>
      !_isSaving && validateShopName(_shopNameController.text) == null;

  @override
  void initState() {
    super.initState();
    _shopNameController.addListener(_onShopNameChanged);
  }

  void _onShopNameChanged() {
    setState(() {});
  }

  @override
  void dispose() {
    _shopNameController.removeListener(_onShopNameChanged);
    _shopNameController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid || _isSaving) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      await widget.controller.logVisit(
        shopName: _shopNameController.text,
        outcome: _selectedOutcome,
        note: _noteController.text,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Log Visit')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextFormField(
                  key: const Key('shopNameField'),
                  controller: _shopNameController,
                  decoration: const InputDecoration(
                    labelText: 'Shop name *',
                    hintText: 'e.g. Sunrise General Store',
                    border: OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) => validateShopName(value ?? ''),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<VisitOutcome>(
                  key: const Key('outcomeDropdown'),
                  initialValue: _selectedOutcome,
                  decoration: const InputDecoration(
                    labelText: 'Outcome',
                    border: OutlineInputBorder(),
                  ),
                  items: VisitOutcome.values
                      .map(
                        (outcome) => DropdownMenuItem<VisitOutcome>(
                          value: outcome,
                          child: Text(outcome.label),
                        ),
                      )
                      .toList(),
                  onChanged: _isSaving
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() {
                              _selectedOutcome = value;
                            });
                          }
                        },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('noteField'),
                  controller: _noteController,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                    hintText: 'Order details or follow-up reminder',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  key: const Key('submitVisitButton'),
                  onPressed: _canSubmit ? _submit : null,
                  child: _isSaving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save Visit'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
