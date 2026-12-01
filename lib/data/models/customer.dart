class Customer {
  const Customer({
    required this.id,
    required this.name,
    this.firstName,
    this.lastName,
    this.email,
    this.phone,
    this.customerNumber,
    this.tier,
    this.totalOrders = 0,
    this.lifetimeValue = 0,
  });

  final String id;
  final String name;
  final String? firstName;
  final String? lastName;
  final String? email;
  final String? phone;
  final String? customerNumber;
  final String? tier;
  final int totalOrders;
  final double lifetimeValue;

  /// Short text for buttons / receipts: the name, else the phone or email.
  String get label {
    final n = name.trim();
    if (n.isNotEmpty && n != 'Customer') return n;
    final p = phone?.trim() ?? '';
    if (p.isNotEmpty) return p;
    final e = email?.trim() ?? '';
    return e.isNotEmpty ? e : 'Customer';
  }

  /// The real person name (first + last) for the edit form — empty when none was saved.
  String get personName => [firstName, lastName].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).join(' ');

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        id: '${j['id']}',
        name: '${j['name'] ?? 'Customer'}',
        firstName: j['firstName'] as String?,
        lastName: j['lastName'] as String?,
        email: j['email'] as String?,
        phone: j['phone'] as String?,
        customerNumber: j['customerNumber'] as String?,
        tier: j['tier'] as String?,
        totalOrders: (j['totalOrders'] as num?)?.toInt() ?? 0,
        lifetimeValue: ((j['lifetimeValue'] as num?) ?? 0).toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'firstName': firstName,
        'lastName': lastName,
        'email': email,
        'phone': phone,
        'customerNumber': customerNumber,
        'tier': tier,
        'totalOrders': totalOrders,
        'lifetimeValue': lifetimeValue,
      };
}
