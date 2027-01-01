import 'package:material_ui/material_ui.dart';
import 'package:pdf_combiner/models/merge_input.dart';

Future<MergeInputType?> showFileTypeDialog(BuildContext context) async =>
    showDialog<MergeInputType>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('File Type'),
        content: const Text('Select a file type'),
        actions: [
          TextButton(
            child: const Text('Path'),
            onPressed: () => Navigator.of(context).pop(MergeInputType.path),
          ),
          TextButton(
            child: const Text('Bytes'),
            onPressed: () => Navigator.of(context).pop(MergeInputType.bytes),
          ),
          TextButton(
            child: const Text('URL'),
            onPressed: () => Navigator.of(context).pop(MergeInputType.url),
          ),
        ],
      ),
    );
