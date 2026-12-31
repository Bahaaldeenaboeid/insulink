import 'dart:js_interop';

import 'package:web/web.dart' as web;

const canPrint = true;

/// Opens the browser's print window (also "Save as PDF") with this page (FR-REP-002).
void printHtml(String html) {
  final frame = web.document.createElement('iframe') as web.HTMLIFrameElement;
  frame.style.cssText = 'position:fixed;width:0;height:0;border:0';
  frame.srcdoc = html.toJS;
  frame.onload = ((web.Event _) {
    final w = frame.contentWindow!;
    w.onafterprint = ((web.Event _) => frame.remove()).toJS;
    w.focus();
    w.print();
  }).toJS;
  web.document.body!.append(frame);
}
