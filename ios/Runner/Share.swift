import UIKit

enum Share {
  /// Opens the share sheet. False when there is no screen to open it on.
  static func open(_ text: String, picture: Data?) -> Bool {
    let scene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    guard var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else {
      return false
    }
    while let next = top.presentedViewController { top = next }
    var items: [Any] = [text]
    if let image = picture.flatMap(UIImage.init(data:)) { items.append(image) }
    let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
    // An iPad asks where it comes out of.
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(
      x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
    top.present(sheet, animated: true)
    return true
  }
}
