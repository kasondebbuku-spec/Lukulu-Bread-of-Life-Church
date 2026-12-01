/// The public "Web Push certificate" key for this Firebase project (Firebase
/// console -> Project settings -> Cloud Messaging -> Web Push certificates ->
/// Generate key pair). It is a public key, safe to keep in the code.
///
/// While it is empty the app does not offer phone notifications at all, so the
/// app can be published before the key exists.
const pushVapidKey =
    'BBnwYTnxtZnPvgwKHJShgNMrQ6AD4ZUVlS6vtto_4S3OOvZAjBwn7ZIqfRnsVTxsx4sqglNZ6LodfiCdS20oNPU';

/// The address of the alerts server (the `alerts-server` folder, hosted for
/// free), such as `https://example.vercel.app`, with no slash at the end. It is
/// not secret. While it is empty the app neither offers nor asks for alerts.
const alertServerUrl =
    'https://lukulu-bread-of-life-church-alerts.vercel.app';
