class ExpensesModel {
  final String id;
  final String name;

  const ExpensesModel({required this.id, required this.name});

  factory ExpensesModel.fromJson(Map<String, dynamic> json) {
    return ExpensesModel(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
    );
  }

  /// The columns of the table, and what the server receives.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{'id': id, 'name': name};
  }
}
