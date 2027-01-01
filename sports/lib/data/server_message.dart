/// Turns an error reply from the server into text for the user. Server faults
/// and empty replies never expose a status code or an internal message.
String serverMessage(int status, Object? raw) {
  if (status == 500 || status == 502 || status == 504) {
    return 'Something went wrong on our side. Please try again.';
  }
  final text = (raw is Map ? raw['message'] : raw)?.toString().trim() ?? '';
  if (text.isEmpty) return 'Something went wrong. Please try again.';
  // The app is newer than the server it talks to.
  if (status == 404 && text == 'Route not found') {
    return 'The ActiScore server is not updated for this yet. Please try again later.';
  }
  return '${text[0].toUpperCase()}${text.substring(1)}';
}
