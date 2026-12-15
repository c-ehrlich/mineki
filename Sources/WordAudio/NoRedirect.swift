import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

package final class NoRedirect: NSObject, URLSessionTaskDelegate {
  package override init() { super.init() }

  package func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}
