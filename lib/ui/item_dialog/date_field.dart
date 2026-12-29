import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;

/// A field that shows a date and opens a calendar to change it.
class DateField extends StatelessWidget {
  static final _format = intl.DateFormat('yyyy年M月d日(E)', 'ja');

  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  const DateField({super.key, required this.date, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final newDate = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(1900),
          lastDate: DateTime(2100, 12, 31),
        );
        if (newDate != null) onChanged(newDate);
      },
      child: InputDecorator(
        decoration: const InputDecoration(
          border: InputBorder.none,
          prefixIcon: Icon(Icons.calendar_today),
        ),
        child: Text(
          _format.format(date),
          style: const TextStyle(fontSize: 20.0),
        ),
      ),
    );
  }
}
