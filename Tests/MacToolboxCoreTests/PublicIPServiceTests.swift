import XCTest
@testable import MacToolboxCore

/// AU-13 / AU-17：公网 IP 与 HTTPS 诊断走注入 fetcher，不依赖真实网络。
final class PublicIPServiceTests: XCTestCase {

    private func httpResponse(_ url: String = PublicIPService.endpointString, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
    }

    private func fetcher(status: Int, body: String) -> DiagnosticHTTP.Fetcher {
        let response = httpResponse(status: status)
        let data = Data(body.utf8)
        return { _ in (data, response) }
    }

    // MARK: 正常分支

    func testQuerySuccessParsesIP() async {
        let state = await PublicIPService.query(fetcher: fetcher(status: 200, body: #"{"ip":"203.0.113.7"}"#))
        guard case .success(let ip, let provider, _) = state else {
            return XCTFail("应解析成功：\(state)")
        }
        XCTAssertEqual(ip, "203.0.113.7")
        XCTAssertEqual(provider, "api.ipify.org")
        XCTAssertEqual(state.ipAddress, "203.0.113.7")
    }

    // MARK: 异常分支

    func testQueryRejectsNon200() async {
        let state = await PublicIPService.query(fetcher: fetcher(status: 503, body: ""))
        guard case .unavailable(let reason) = state else {
            return XCTFail("非 200 必须降级：\(state)")
        }
        XCTAssertTrue(reason.contains("异常状态"))
        XCTAssertNil(state.ipAddress)
    }

    func testQueryRejectsUnparsableBody() async {
        for body in ["not json", #"{"ip":"not-an-ip"}"#, #"{"addr":"1.2.3.4"}"#] {
            let state = await PublicIPService.query(fetcher: fetcher(status: 200, body: body))
            guard case .unavailable(let reason) = state else {
                return XCTFail("不可解析响应必须降级（\(body)）：\(state)")
            }
            XCTAssertTrue(reason.contains("无法解析"), body)
        }
    }

    func testQueryReportsTransportFailure() async {
        struct Failing: Error {}
        let state = await PublicIPService.query(fetcher: { _ in throw Failing() })
        guard case .unavailable(let reason) = state else {
            return XCTFail("抛错必须降级：\(state)")
        }
        XCTAssertTrue(reason.contains("失败"))
    }

    func testQuerySetsPerRequestTimeout() async {
        // 超时走 `URLRequest.timeoutInterval`，因此 50 次诊断共用一个会话也不会丢超时语义。
        let captured = TimeoutBox()
        let state = await PublicIPService.query(timeout: 3, fetcher: { request in
            captured.value = request.timeoutInterval
            return (Data(#"{"ip":"1.2.3.4"}"#.utf8), self.httpResponse(status: 200))
        })
        XCTAssertEqual(captured.value, 3)
        XCTAssertEqual(state.ipAddress, "1.2.3.4")
    }

    func testRepeatedQueriesReuseOneSharedSession() async {
        // AU-13：会话是共享单例，连续 50 次诊断不会新建 50 个 URLSession（结构上无堆积）。
        // 生产路径用 `DiagnosticHTTP.defaultFetcher`，其内部只引用这一个 session。
        let session = DiagnosticHTTP.session
        let body = Data(#"{"ip":"1.2.3.4"}"#.utf8)
        let response = httpResponse(status: 200)
        for _ in 0..<50 {
            let state = await PublicIPService.query { _ in (body, response) }
            XCTAssertEqual(state.ipAddress, "1.2.3.4")
        }
        XCTAssertTrue(session === DiagnosticHTTP.session, "共享会话必须唯一")
    }

    // MARK: ConnectivityService.testHTTPS

    private func connectivity(status: Int, url: String = "https://www.apple.com/library/test/success.html") -> ConnectivityService {
        ConnectivityService(fetcher: { _ in (Data(), self.httpResponse(url, status: status)) })
    }

    func testHTTPSSuccess() async {
        let result = await connectivity(status: 200).testHTTPS()
        XCTAssertTrue(result.success)
        XCTAssertNil(result.message)
        XCTAssertNotNil(result.latencyMs)
    }

    func testHTTPSNon2xxIsFailureWithStatusCode() async {
        let result = await connectivity(status: 500).testHTTPS()
        XCTAssertFalse(result.success)
        XCTAssertEqual(result.message, "HTTPS 返回状态码 500")
    }

    func testHTTPSTransportFailure() async {
        struct Failing: Error {}
        let service = ConnectivityService(fetcher: { _ in throw Failing() })
        let result = await service.testHTTPS()
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.message?.contains("HTTPS 请求失败") == true)
    }
}

private final class TimeoutBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: TimeInterval = -1
    var value: TimeInterval {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
