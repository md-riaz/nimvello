class ExpensesModel {
  final String id;
  final String name;
  final num amount;
  final DateTime? spentOn;

  const ExpensesModel({
    required this.id,
    required this.name,
    required this.amount,
    this.spentOn,
  });

  factory ExpensesModel.fromJson(Map<String, dynamic> json) {
    return ExpensesModel(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
      amount: num.tryParse('${json['amount']}') ?? 0,
      spentOn: DateTime.tryParse('${json['spent_on']}'),
    );
  }

  /// The columns of the table, and what the server receives.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'amount': amount,
      'spent_on': spentOn?.toIso8601String().split('T').first,
    };
  }
}
