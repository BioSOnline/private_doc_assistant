import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxFlutterInitialize;
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    // Required because we open PdfDocuments without a pdfrx viewer widget.
    await pdfrxFlutterInitialize();
    final controller = await AppController.create();
    runApp(DocAssistantApp(controller: controller));
  } catch (error) {
    runApp(StartupErrorApp(error: error));
  }
}
