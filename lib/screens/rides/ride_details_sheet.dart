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

  int _seats = 3;

  @override
  void dispose() {
    _vehicleName.dispose();
    _vehicleNumber.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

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

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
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
                textCapitalization: TextCapitalization.words,
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: 'Vehicle (e.g. Swift Dzire, white)',
                  prefixIcon: Icon(Icons.directions_car_rounded),
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter the vehicle name'
                    : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _vehicleNumber,
                textCapitalization: TextCapitalization.characters,
                maxLength: 20,
                decoration: const InputDecoration(
                  labelText: 'Vehicle number (e.g. GJ 05 AB 1234)',
                  prefixIcon: Icon(Icons.pin_rounded),
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter the vehicle number'
                    : null,
              ),
              const SizedBox(height: 8),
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