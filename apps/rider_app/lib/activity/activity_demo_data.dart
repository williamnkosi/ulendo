/// Presentation-only fixtures. Lists are read-only inputs.
class SampleCurrentRide {
  const SampleCurrentRide({
    required this.statusLabel,
    required this.pickup,
    required this.destination,
    required this.driverName,
    required this.vehicleLabel,
  });
  final String statusLabel, pickup, destination, driverName, vehicleLabel;
}

class SampleFareLine {
  const SampleFareLine({required this.label, required this.amountLabel});
  final String label, amountLabel;
}

class SamplePastRide {
  const SamplePastRide({
    required this.reference,
    required this.dateTimeLabel,
    required this.pickup,
    required this.destination,
    required this.driverName,
    required this.vehicleLabel,
    required this.paymentMethodLabel,
    required this.fareLines,
    required this.totalLabel,
  });
  final String reference,
      dateTimeLabel,
      pickup,
      destination,
      driverName,
      vehicleLabel,
      paymentMethodLabel,
      totalLabel;
  final List<SampleFareLine> fareLines;
}

const sampleCurrentRide = SampleCurrentRide(
  statusLabel: 'Driver on the way',
  pickup: 'Area 43, Lilongwe',
  destination: 'City Mall, Lilongwe',
  driverName: 'Thoko Banda',
  vehicleLabel: 'Silver Toyota Corolla · LL 2048',
);
const samplePastRides = <SamplePastRide>[
  SamplePastRide(
    reference: 'SAMPLE-003',
    dateTimeLabel: '3 Dec 2026 · 14:30',
    pickup: 'Area 18, Lilongwe',
    destination: 'Gateway Mall, Lilongwe',
    driverName: 'Chikondi Phiri',
    vehicleLabel: 'White Honda Fit · LL 3102',
    paymentMethodLabel: 'Cash (sample)',
    fareLines: [
      SampleFareLine(label: 'Base fare', amountLabel: 'MK 1,000'),
      SampleFareLine(label: 'Distance', amountLabel: 'MK 2,000'),
      SampleFareLine(label: 'Time', amountLabel: 'MK 500'),
      SampleFareLine(label: 'Service fee', amountLabel: 'MK 500'),
    ],
    totalLabel: 'MK 4,000',
  ),
  SamplePastRide(
    reference: 'SAMPLE-002',
    dateTimeLabel: '2 Dec 2026 · 09:15',
    pickup: 'Old Town, Lilongwe',
    destination: 'Kamuzu Central Hospital, Lilongwe',
    driverName: 'Tadala Mbewe',
    vehicleLabel: 'Blue Toyota Vitz · LL 4721',
    paymentMethodLabel: 'Card ending 4242 (sample)',
    fareLines: [
      SampleFareLine(label: 'Base fare', amountLabel: 'MK 1,000'),
      SampleFareLine(label: 'Distance', amountLabel: 'MK 3,000'),
      SampleFareLine(label: 'Time', amountLabel: 'MK 750'),
      SampleFareLine(label: 'Service fee', amountLabel: 'MK 500'),
    ],
    totalLabel: 'MK 5,250',
  ),
  SamplePastRide(
    reference: 'SAMPLE-001',
    dateTimeLabel: '1 Dec 2026 · 17:45',
    pickup: 'Area 10, Lilongwe',
    destination: 'Bingu National Stadium, Lilongwe',
    driverName: 'Mphatso Tembo',
    vehicleLabel: 'Black Nissan Note · LL 5823',
    paymentMethodLabel: 'Cash (sample)',
    fareLines: [
      SampleFareLine(label: 'Base fare', amountLabel: 'MK 1,000'),
      SampleFareLine(label: 'Distance', amountLabel: 'MK 4,000'),
      SampleFareLine(label: 'Time', amountLabel: 'MK 1,000'),
      SampleFareLine(label: 'Service fee', amountLabel: 'MK 500'),
    ],
    totalLabel: 'MK 6,500',
  ),
];
