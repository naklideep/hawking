import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

class RideDetails {
  final LatLng pickup;
  final String vehicleName;
  final String vehicleNumber;
  final int seats;

  const RideDetails({
    required this.pickup,
    required this.vehicleName,
    required this.vehicleNumber,
    required this.seats,
  });
}

/// Driver flow when creating a ride: enter vehicle name, vehicle number
/// and passenger seats. The pickup point is the one the driver already
/// chose on the create-ride screen.
///
/// Returns null if the driver cancels.
Future<RideDetails?> collectRideDetails(
    BuildContext context, {
      required LatLng pickup,
    }) {
  return showModalBottomSheet<RideDetails>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    // Keeps the sheet a sensible width on tablets and web.
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _RideDetailsSheet(pickup: pickup),
  );
}

class _RideDetailsSheet extends StatefulWidget {
  final LatLng pickup;

  const _RideDetailsSheet({required this.pickup});

  @override
  State<_RideDetailsSheet> createState() => _RideDetailsSheetState();
}

class _RideDetailsSheetState extends State<_RideDetailsSheet> {
  final _formKey = GlobalKey<FormState>();
  final _vehicleName = TextEditingController();
  final _vehicleNumber = TextEditingController();
  final _nameFocus = FocusNode();
  final _numberFocus = FocusNode();

  int _seats = 3;

  // Stops a double tap on Continue from popping twice. The second pop would
  // close the Create Ride screen behind this sheet.
  bool _done = false;

  @override
  void dispose() {
    _vehicleName.dispose();
    _vehicleNumber.dispose();
    _nameFocus.dispose();
    _numberFocus.dispose();
    super.dispose();
  }

  void _submit() {
    if (_done) return;

    final valid = _formKey.currentState!.validate();

    if (!valid) {
      // The error text can be scrolled out of view, so jump to the first
      // invalid field. Focusing it also scrolls it into view. Without this,
      // Continue looks dead because nothing visible happens.
      if (_vehicleName.text.trim().isEmpty) {
        _nameFocus.requestFocus();
      } else {
        _numberFocus.requestFocus();
      }
      return;
    }

    _done = true;
    FocusScope.of(context).unfocus();

    Navigator.of(context).pop(
      RideDetails(
        pickup: widget.pickup,
        vehicleName: _vehicleName.text.trim(),
        vehicleNumber: _vehicleNumber.text.trim(),
        seats: _seats,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);

    // Keyboard height when it is open, otherwise the system navigation bar
    // inset. Without the second value the Continue button can sit under the
    // gesture / navigation bar and taps never reach it.
    final bottomInset =
    math.max(media.viewInsets.bottom, media.padding.bottom);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 16),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Vehicle & seats',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Passengers will meet you at the pickup point you chose.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _vehicleName,
                focusNode: _nameFocus,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                maxLength: 60,
                scrollPadding: const EdgeInsets.only(bottom: 120),
                onFieldSubmitted: (_) => _numberFocus.requestFocus(),
                decoration: const InputDecoration(
                  labelText: 'Vehicle (e.g. Swift Dzire, white)',
                  prefixIcon: Icon(Icons.directions_car_rounded),
                  border: OutlineInputBorder(),
                  // Hides the 0/60 counter so the form stays short.
                  counterText: '',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter the vehicle name'
                    : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _vehicleNumber,
                focusNode: _numberFocus,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                maxLength: 20,
                scrollPadding: const EdgeInsets.only(bottom: 120),
                // Done on the keyboard submits the form.
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Vehicle number (e.g. GJ 05 AB 1234)',
                  prefixIcon: Icon(Icons.pin_rounded),
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter the vehicle number'
                    : null,
              ),
              const SizedBox(height: 16),
              Text(
                'Seats available for passengers',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  IconButton.filledTonal(
                    onPressed:
                    _seats > 1 ? () => setState(() => _seats--) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      '$_seats',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed:
                    _seats < 7 ? () => setState(() => _seats++) : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _submit,
                  icon: const Icon(Icons.check),
                  label: const Text('Continue'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.all(16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}                                                                               