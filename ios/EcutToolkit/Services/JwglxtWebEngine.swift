import Foundation
import UIKit
import WebKit

/// Core WKWebView engine bridging ECUT Unified Auth (CAS / aTrust WebVPN),
/// eHall Portal, and Zhengfang jwglxt AJAX/DOM operations.
@MainActor
final class JwglxtWebEngine: NSObject {
    enum PortalStage: Equatable {
        case idle
        case loginPage
        case atrustCenter
        case ehallReady
        case jwglxtReady
    }

    static let appIdJwglxt = "5840761167730313"
    static let appIdSchedule = "6074317296809839"
    static let appIdGrades = "6074322068703061"
    static let appIdGrabber = "6074317972613881"

    private(set) var detectedAtrustOrigin: String?
    private(set) var detectedEhallOrigin: String?
    private(set) var detectedJwglxtBase: String?
    private(set) var currentLoadedUrl: String = ""
    private(set) var isSessionLiveVerified: Bool = false

    private var dynamicJwAppId: String = appIdJwglxt
    private var dynamicScheduleAppId: String = appIdSchedule
    private var dynamicGradesAppId: String = appIdGrades
    private var dynamicGrabberAppId: String = appIdGrabber

    private var autoJumpedFromEhall = false
    private var autoJumpedFromAtrust = false
    private var isInspectingAtrustCenter = false
    private var activeRoute: NetworkRoute = .campusEhall
    private var lastNotifiedLoginSignature: String = ""
    private var lastNotifiedLoginAt: Date = .distantPast
    private var urlObservation: NSKeyValueObservation?
    private var pendingScheduleRequest: (Int, Int)?
    private var pendingGradesRequest = false
    private var pendingAcademicProgress = false
    private var pendingEmptyRoomMeta = false
    private var pendingCampusChange: String?
    private var pendingEmptyRoomQuery: PendingEmptyRoomQuery?
    private var pendingTranscriptRequest: (Bool, String)?
    private var activeTranscriptDownloadA3 = false
    private var activeTranscriptFormatLabel: String = "中文成绩单"
    private var isTranscriptCapturing = false
    var studentDisplayName: String = ""

    private struct TranscriptDownloadContext {
        let isA3: Bool
        let depth: Int
        let triedExportOp: Bool
        let sourceURL: URL
        let destURL: URL
    }

    private var activeDownloads: [ObjectIdentifier: TranscriptDownloadContext] = [:]
    private var pendingNavigationDownload: TranscriptDownloadContext?

    private struct PendingEmptyRoomQuery {
        let xnm: String
        let xqm: String
        let campusId: String
        let buildingId: String
        let categoryId: String
        let week: Int
        let dayOfWeek: Int
        let sections: [Int]
        let keyword: String
    }

    private var _webView: WKWebView?

    // Callbacks
    var onPortalStageChanged: ((PortalStage, String, String) -> Void)?
    var onJwglxtReady: ((String) -> Void)?
    var onScheduleFetched: ((String, Int, Int) -> Void)?
    var onScheduleError: ((String) -> Void)?
    var onGradesFetched: ((String) -> Void)?
    var onGradesError: ((String) -> Void)?
    var onPageUrlChanged: ((String, String) -> Void)?
    var onLoginPageReady: ((String) -> Void)?
    var onLoginInjectResult: ((String, String, Bool) -> Void)?
    var onNavigationFailed: ((String) -> Void)?

    // Extended feature callbacks
    var onSelectableCoursesFetched: ((String) -> Void)?
    var onDirectSelectFeedback: ((String, Bool) -> Void)?
    var onGrabberEvent: ((String, LogLevel, String?) -> Void)?
    var onGrabSuccess: ((String, String) -> Void)?
    var onPingjiaoListFetched: ((String) -> Void)?
    var onPingjiaoFeedback: ((String, Int) -> Void)?
    var onAcademicProgressFetched: ((String) -> Void)?
    var onAcademicProgressError: ((String) -> Void)?
    var onEmptyRoomMetaFetched: ((String) -> Void)?
    var onEmptyRoomBuildingsUpdated: ((String) -> Void)?
    var onEmptyClassroomsFetched: ((String) -> Void)?
    var onEmptyClassroomsError: ((String) -> Void)?
    var onTranscriptPdfReady: ((URL, String, Bool) -> Void)?
    var onTranscriptPdfError: ((String) -> Void)?
    var onTranscriptDebugLog: ((String) -> Void)?

    func restoreSavedJwglxtBase(_ saved: String?) {
        if let saved, !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, detectedJwglxtBase == nil {
            detectedJwglxtBase = saved.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
    }

    func getOrCreateWebView() -> WKWebView {
        if let existing = _webView {
            return existing
        }

        let contentController = WKUserContentController()
        contentController.add(WeakScriptMessageHandler(delegate: self), name: "ecutBridge")

        let shimJs = """
        (function() {
            try {
                var fakeChromeUa = '5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
                Object.defineProperty(navigator, 'platform', { get: function() { return 'Win32'; } });
                Object.defineProperty(navigator, 'appVersion', { get: function() { return fakeChromeUa; } });
                Object.defineProperty(navigator, 'vendor', { get: function() { return 'Google Inc.'; } });
                Object.defineProperty(navigator, 'maxTouchPoints', { get: function() { return 0; } });
                if (!window.chrome) { window.chrome = { runtime: {}, app: {} }; }
                try { if ('safari' in window) { delete window.safari; } } catch (se) {}
                try {
                    Object.defineProperty(navigator, 'userAgentData', {
                        get: function() {
                            return {
                                brands: [{ brand: 'Google Chrome', version: '131' }, { brand: 'Chromium', version: '131' }],
                                mobile: false,
                                platform: 'Windows'
                            };
                        }
                    });
                } catch (ue) {}
            } catch (e) {}
            if (window.EcutAndroidBridge) return;
            var methods = [
                'onEhallAppsDiscovered',
                'onScheduleJson',
                'onScheduleFetchError',
                'onGradesJson',
                'onGradesNeedDomFallback',
                'onLoginInjectResult',
                'onSelectableCoursesJson',
                'onDirectSelectResult',
                'onGrabEvent',
                'onGrabSuccess',
                'onPingjiaoListJson',
                'onPingjiaoResult',
                'onAcademicProgressJson',
                'onAcademicProgressFail',
                'onEmptyRoomMetaJson',
                'onEmptyRoomBuildingsJson',
                'onEmptyClassroomsJson',
                'onEmptyClassroomsFail',
                'onTranscriptPdfUrl',
                'onTranscriptPdfBase64',
                'onTranscriptPdfFail',
                'onTranscriptPdfError',
                'onTranscriptDebugLog',
                'onSpaUrlChanged',
                'onAtrustAction'
            ];
            var bridge = {};
            methods.forEach(function(name) {
                bridge[name] = function() {
                    var args = Array.prototype.slice.call(arguments);
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ecutBridge) {
                        window.webkit.messageHandlers.ecutBridge.postMessage({
                            action: name,
                            args: args
                        });
                    }
                };
            });
            window.EcutAndroidBridge = bridge;

            if (!window.__ecutOpenFnPatched) {
                window.__ecutOpenFnPatched = true;
                function navigateTopSafely(v) {
                    if (!v || v === 'about:blank' || String(v).indexOf('javascript:') === 0) return;
                    try {
                        if (window.top && window.top.location) {
                            window.top.location.href = v;
                            return;
                        }
                    } catch (err) {}
                    window.location.href = v;
                }
                function createSameTabProxy() {
                    var locProxy = {
                        replace: function(v) { navigateTopSafely(v); },
                        assign: function(v) { navigateTopSafely(v); }
                    };
                    Object.defineProperty(locProxy, 'href', {
                        get: function() { return window.location.href; },
                        set: function(v) { navigateTopSafely(v); }
                    });
                    var proxyWin = {
                        closed: false,
                        close: function() {},
                        focus: function() {},
                        blur: function() {},
                        document: { write: function() {}, open: function() {}, close: function() {} }
                    };
                    Object.defineProperty(proxyWin, 'location', {
                        get: function() { return locProxy; },
                        set: function(v) { navigateTopSafely(v); }
                    });
                    return proxyWin;
                }
                window.open = function(u) {
                    if (u && typeof u === 'string' && u !== 'about:blank' && u.indexOf('javascript:') !== 0) {
                        navigateTopSafely(u);
                        return window;
                    }
                    return createSameTabProxy();
                };
                window.__ecutOpenPatched = true;
                document.addEventListener('click', function(e) {
                    var a = e.target && e.target.closest ? e.target.closest('a[target="_blank"]') : null;
                    if (a && a.href && a.href.indexOf('http') === 0) a.removeAttribute('target');
                }, true);
            }

            if (window === window.top && !window.__ecutSpaPatched) {
                window.__ecutSpaPatched = true;

                var lastHref = window.location.href;
                function notifySpaRoute() {
                    setTimeout(function() {
                        try {
                            var nowHref = window.location.href;
                            if (nowHref && nowHref !== lastHref) {
                                lastHref = nowHref;
                                bridge.onSpaUrlChanged(nowHref, document.title || '');
                            }
                        } catch (err) {}
                    }, 35);
                }
                window.addEventListener('hashchange', notifySpaRoute);
                window.addEventListener('popstate', notifySpaRoute);
                var origPush = history.pushState;
                if (typeof origPush === 'function') {
                    history.pushState = function() {
                        var res = origPush.apply(this, arguments);
                        notifySpaRoute();
                        return res;
                    };
                }
                var origReplace = history.replaceState;
                if (typeof origReplace === 'function') {
                    history.replaceState = function() {
                        var res = origReplace.apply(this, arguments);
                        notifySpaRoute();
                        return res;
                    };
                }
            }
        })();
        """
        let shimScript = WKUserScript(source: shimJs, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        contentController.addUserScript(shimScript)

        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.customUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        wv.allowsBackForwardNavigationGestures = true
        urlObservation = wv.observe(\.url, options: [.new]) { [weak self] webView, _ in
            guard let self else { return }
            DispatchQueue.main.async {
                if let urlStr = webView.url?.absoluteString, urlStr != self.currentLoadedUrl {
                    self.handleUrlTransition(urlStr, title: webView.title ?? "", isPageFinished: false)
                }
            }
        }
        _webView = wv
        return wv
    }

    func loadUrl(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        getOrCreateWebView().load(URLRequest(url: url))
    }

    func loadPortal(route: NetworkRoute) {
        activeRoute = route
        autoJumpedFromEhall = false
        autoJumpedFromAtrust = false
        isInspectingAtrustCenter = false
        lastNotifiedLoginSignature = ""
        lastNotifiedLoginAt = .distantPast

        if let base = detectedJwglxtBase {
            let baseIsAtrust = base.lowercased().contains("atrust")
            if (route == .atrustWebVpn) != baseIsAtrust {
                detectedJwglxtBase = nil
                isSessionLiveVerified = false
            }
        }
        if let ehall = detectedEhallOrigin {
            let ehallIsAtrust = ehall.lowercased().contains("atrust")
            if (route == .atrustWebVpn) != ehallIsAtrust {
                detectedEhallOrigin = nil
            }
        }

        switch route {
        case .campusEhall:
            // Direct SSO entry to jwglxt appShow skips ehall desktop browser-compat splash & enters CAS/jwglxt in 1 hop.
            loadUrl("\(route.ehallOrigin)/appShow?appId=\(dynamicJwAppId)")
        case .atrustWebVpn:
            loadUrl(route.portalUrl)
        }
    }

    func enterJwglxtViaSso(route: NetworkRoute) {
        activeRoute = route
        autoJumpedFromAtrust = false
        autoJumpedFromEhall = false
        isInspectingAtrustCenter = false
        let wantAtrust = (route == .atrustWebVpn)
        let compatibleEhall = detectedEhallOrigin.flatMap { ($0.lowercased().contains("atrust") == wantAtrust) ? $0 : nil }
        let compatibleBase = detectedJwglxtBase.flatMap { ($0.lowercased().contains("atrust") == wantAtrust) ? $0 : nil }
        if let detectedEhall = compatibleEhall, !detectedEhall.isEmpty {
            loadUrl("\(detectedEhall)/appShow?appId=\(dynamicJwAppId)")
        } else if let base = compatibleBase, !base.isEmpty {
            loadUrl("\(base)/xtgl/index_initMenu.html")
        } else {
            loadUrl("\(route.ehallOrigin)/appShow?appId=\(dynamicJwAppId)")
        }
    }

    func presentNativeWebPrint() {
        let wv = getOrCreateWebView()
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = wv.title ?? "东华理工教务网页"
        controller.printInfo = info
        controller.printFormatter = wv.viewPrintFormatter()
        controller.present(animated: true, completionHandler: nil)
    }

    func logoutAndClearSession(completion: @escaping () -> Void = {}) {
        detectedAtrustOrigin = nil
        detectedEhallOrigin = nil
        detectedJwglxtBase = nil
        currentLoadedUrl = ""
        isSessionLiveVerified = false
        autoJumpedFromEhall = false
        autoJumpedFromAtrust = false
        isInspectingAtrustCenter = false
        lastNotifiedLoginSignature = ""
        lastNotifiedLoginAt = .distantPast
        pendingScheduleRequest = nil
        pendingGradesRequest = false
        pendingAcademicProgress = false
        pendingEmptyRoomMeta = false
        pendingEmptyRoomQuery = nil
        pendingCampusChange = nil
        pendingTranscriptRequest = nil
        isTranscriptCapturing = false
        activeDownloads.removeAll()
        pendingNavigationDownload = nil

        _webView?.stopLoading()
        if let blank = URL(string: "about:blank") {
            _webView?.load(URLRequest(url: blank))
        }

        let dataTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: dataTypes, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    // MARK: - Schedule & Grades

    @discardableResult
    func fetchScheduleFromJwglxt(year: Int, term: Int, allowAutoDetect: Bool = false) -> Bool {
        guard let base = detectedJwglxtBase else { return false }
        let curOrigin = extractOrigin(currentLoadedUrl)
        let targetOrigin = extractOrigin(base)
        if curOrigin == nil || curOrigin != targetOrigin {
            pendingScheduleRequest = (year, term)
            loadUrl("\(base)/xtgl/index_initMenu.html")
            return true
        }
        executeSameOriginScheduleFetch(year: year, term: term, base: base, allowAutoDetect: allowAutoDetect)
        return true
    }

    @discardableResult
    func fetchAllGradesFromJwglxt() -> Bool {
        guard let base = detectedJwglxtBase else { return false }
        let curOrigin = extractOrigin(currentLoadedUrl)
        let targetOrigin = extractOrigin(base)
        if curOrigin == nil || curOrigin != targetOrigin {
            pendingGradesRequest = true
            loadUrl("\(base)/xtgl/index_initMenu.html")
            return true
        }
        executeSameOriginGradesFetch(base: base)
        return true
    }

    // MARK: - Grabber & Course Selection (N253512)

    @discardableResult
    func openGrabberPage(route: NetworkRoute) -> Bool {
        if let base = detectedJwglxtBase {
            loadUrl("\(base)/xsxk/zzxkyzb_cxZzxkYzbIndex.html?gnmkdm=N253512&layout=default")
            return true
        }
        let origin = detectedEhallOrigin ?? route.ehallOrigin
        loadUrl("\(origin)/appShow?appId=\(dynamicGrabberAppId)")
        return false
    }

    func fetchSelectableCoursesFromPage(autoClickQuery: Bool = true) {
        let clickFlag = autoClickQuery ? "true" : "false"
        let js = """
        (function() {
            try {
                var path = (location.pathname || '').toLowerCase();
                if (path.indexOf('/xsxk/') < 0) {
                    window.EcutAndroidBridge.onSelectableCoursesJson(JSON.stringify({
                        tabs: [], courses: [],
                        notice: '尚未进入教务选课页，请先登录教务或点击「拉取列表」进入选课系统'
                    }));
                    return;
                }
                if (\(clickFlag)) {
                    var qBtn = document.querySelector('#btn_query, button[id*="query"], button.btn-primary');
                    if (qBtn && (qBtn.textContent || '').indexOf('查询') >= 0) qBtn.click();
                }
                var tries = 0;
                function collect() {
                    tries++;
                    var tabs = [];
                    var tabLinks = document.querySelectorAll('#nav_tab li a, ul.nav-tabs li a');
                    for (var t = 0; t < tabLinks.length; t++) {
                        var a = tabLinks[t];
                        var tName = (a.textContent || '').replace(/\\s+/g, ' ').trim();
                        if (!tName) continue;
                        var li = a.parentElement;
                        var active = (li && li.className && li.className.indexOf('active') >= 0) ||
                                     (a.className && a.className.indexOf('active') >= 0);
                        tabs.push({ index: t, name: tName, active: !!active });
                    }
                    var courses = [];
                    var rows = document.querySelectorAll('table tbody tr.body_tr, table tbody tr');
                    for (var i = 0; i < rows.length; i++) {
                        var row = rows[i];
                        var txt = (row.textContent || '').replace(/\\s+/g, ' ').trim();
                        if (!txt || txt.length < 4) continue;
                        var g = function(sel) {
                            var el = row.querySelector(sel);
                            return el ? (el.textContent || el.value || '').replace(/\\s+/g, ' ').trim() : '';
                        };
                        var name = g('td.jxbmc, td.kcmc, td[data-field="jxbmc"], td[data-field="kcmc"]');
                        var kch = g('td.kch_id, td.kch, td[data-field="kch_id"], td[data-field="kch"]');
                        var teacher = g('td.jsxmzc, td.jsxm, td[data-field="jsxmzc"]');
                        var timeInfo = g('td.sksj, td[data-field="sksj"]');
                        var location = g('td.jxdd, td[data-field="jxdd"]');
                        var credit = g('td.xf, td[data-field="xf"]');
                        var capacity = g('td.rsxx, td.yxzrs, td[data-field="rsxx"]');
                        var jxbId = g('td.jxb_id, input[name="jxb_id"]') || row.getAttribute('id') || ('row_' + i);
                        if (!name && !kch) continue;
                        var btns = row.querySelectorAll('button, a.btn, input[type="button"]');
                        var hasDrop = txt.indexOf('退选') >= 0;
                        var hasSelect = false;
                        for (var b = 0; b < btns.length; b++) {
                            var bt = (btns[b].textContent || btns[b].value || '').trim();
                            if (bt.indexOf('退选') >= 0) hasDrop = true;
                            else if (bt.indexOf('选课') >= 0) hasSelect = true;
                        }
                        var isFull = txt.indexOf('已满') >= 0;
                        if (!isFull && capacity.indexOf('/') >= 0) {
                            var cp = capacity.split('/');
                            var curN = parseInt(cp[0], 10);
                            var maxN = parseInt(cp[1], 10);
                            if (!isNaN(curN) && !isNaN(maxN) && maxN > 0 && curN >= maxN) isFull = true;
                        }
                        courses.push({
                            id: jxbId, kch: kch, name: name || kch, teacher: teacher || '未知教师',
                            credit: credit, timeInfo: timeInfo || '见教务详情', location: location,
                            capacity: capacity || (isFull ? '已满' : '-'),
                            isSelected: hasDrop, isFull: isFull && !hasDrop, canSelect: hasSelect && !hasDrop && !isFull
                        });
                    }
                    var notice = '';
                    if (courses.length === 0) {
                        var bodyTxt = (document.body && document.body.innerText) ? document.body.innerText : '';
                        if (bodyTxt.indexOf('非选课时间') >= 0 || bodyTxt.indexOf('未开放') >= 0 || bodyTxt.indexOf('选课尚未开始') >= 0) {
                            notice = '当前不在学校自主选课开放时段（可在「捡漏监控」提前配好目标课程）';
                        } else if (tries < 6) {
                            setTimeout(collect, 450);
                            return;
                        } else {
                            notice = '当前分类下暂未查询到可选课程';
                        }
                    }
                    window.EcutAndroidBridge.onSelectableCoursesJson(JSON.stringify({ tabs: tabs, courses: courses, notice: notice }));
                }
                setTimeout(collect, 550);
            } catch (e) {
                window.EcutAndroidBridge.onSelectableCoursesJson(JSON.stringify({ tabs: [], courses: [], notice: '读取选课列表异常: ' + e.message }));
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    func switchSelectableCategoryTab(_ tabIndex: Int) {
        let js = """
        (function() {
            try {
                var tabLinks = document.querySelectorAll('#nav_tab li a, ul.nav-tabs li a');
                if (tabLinks && tabLinks[\(tabIndex)]) tabLinks[\(tabIndex)].click();
            } catch (e) {}
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            self?.fetchSelectableCoursesFromPage(autoClickQuery: true)
        }
    }

    func triggerDirectSelectOrDrop(rowId: String, courseName: String, isDrop: Bool) {
        let qId = escapeJsQuoted(rowId)
        let qName = escapeJsQuoted(courseName)
        let targetAction = isDrop ? "退选" : "选课"
        let js = """
        (function() {
            try {
                var rows = document.querySelectorAll('table tbody tr.body_tr, table tbody tr');
                var targetRow = null;
                for (var i = 0; i < rows.length; i++) {
                    var r = rows[i];
                    var jxbEl = r.querySelector('td.jxb_id, input[name="jxb_id"]');
                    var jxbVal = jxbEl ? (jxbEl.textContent || jxbEl.value || '').trim() : '';
                    if (jxbVal === \(qId) || r.getAttribute('id') === \(qId) || ('row_' + i) === \(qId)) {
                        targetRow = r; break;
                    }
                }
                if (!targetRow) {
                    for (var j = 0; j < rows.length; j++) {
                        if ((rows[j].textContent || '').indexOf(\(qName)) >= 0) { targetRow = rows[j]; break; }
                    }
                }
                if (!targetRow) {
                    window.EcutAndroidBridge.onDirectSelectResult('未在当前页面找到该教学班，请先刷新列表', false);
                    return;
                }
                var btns = targetRow.querySelectorAll('button, a, input[type="button"]');
                var actionBtn = null;
                for (var b = 0; b < btns.length; b++) {
                    var bt = (btns[b].textContent || btns[b].value || '').trim();
                    if ('\(targetAction)' === '退选' && bt.indexOf('退选') >= 0) { actionBtn = btns[b]; break; }
                    if ('\(targetAction)' === '选课' && bt.indexOf('选课') >= 0 && bt.indexOf('退选') < 0) { actionBtn = btns[b]; break; }
                }
                if (!actionBtn) {
                    window.EcutAndroidBridge.onDirectSelectResult('该课程当前无法执行「\(targetAction)」', false);
                    return;
                }
                actionBtn.click();
                setTimeout(function() {
                    var okBtn = document.querySelector('button[data-bb-handler="ok"], #btn_ok, .bootbox-accept');
                    if (okBtn) okBtn.click();
                    setTimeout(function() {
                        var alertEl = document.querySelector('.bootbox-body, .modal-body');
                        var alertTxt = alertEl ? (alertEl.textContent || '').replace(/\\s+/g, ' ').trim() : '';
                        var closeBtn = document.querySelector('button[data-bb-handler="ok"], .bootbox-close-button, .modal .close');
                        if (closeBtn) closeBtn.click();
                        window.EcutAndroidBridge.onDirectSelectResult(
                            alertTxt ? ('教务提示：' + alertTxt) : ('已提交「\(targetAction)」请求：' + \(qName)), true
                        );
                    }, 700);
                }, 450);
            } catch (e) {
                window.EcutAndroidBridge.onDirectSelectResult('\(targetAction) 操作异常: ' + e.message, false);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            self?.fetchSelectableCoursesFromPage(autoClickQuery: false)
        }
    }

    func executeDomGrabStep(targetsJson: String, autoRefresh: Bool) {
        let qTargets = escapeJsQuoted(targetsJson)
        let refreshFlag = autoRefresh ? "true" : "false"
        let js = """
        (function() {
            try {
                var path = (location.pathname || '').toLowerCase();
                if (path.indexOf('/xsxk/') < 0) {
                    window.EcutAndroidBridge.onGrabEvent('当前不在选课页面，请先进入选课系统', 'WARNING', null);
                    return;
                }
                if (\(refreshFlag)) {
                    var qBtn = document.querySelector('#btn_query, button[id*="query"], button.btn-primary');
                    if (qBtn && (qBtn.textContent || '').indexOf('查询') >= 0) qBtn.click();
                }
                var targets = JSON.parse(\(qTargets));
                setTimeout(function() {
                    var rows = document.querySelectorAll('table tbody tr.body_tr, table tbody tr');
                    var matched = false;
                    for (var t = 0; t < targets.length; t++) {
                        var tg = targets[t];
                        var code = String(tg.code || '').toLowerCase();
                        if (!code) continue;
                        for (var i = 0; i < rows.length; i++) {
                            var row = rows[i];
                            var txt = (row.textContent || '').replace(/\\s+/g, ' ');
                            if (txt.toLowerCase().indexOf(code) < 0) continue;
                            if (txt.indexOf('退选') >= 0) {
                                window.EcutAndroidBridge.onGrabSuccess(tg.code, '检测到该课程已在已选列表中');
                                matched = true;
                                return;
                            }
                            if (txt.indexOf('已满') >= 0) continue;
                            var btns = row.querySelectorAll('button, a.btn, input[type="button"]');
                            for (var b = 0; b < btns.length; b++) {
                                var bt = (btns[b].textContent || btns[b].value || '').trim();
                                if (bt.indexOf('选课') >= 0 && bt.indexOf('退选') < 0) {
                                    btns[b].click();
                                    setTimeout(function() {
                                        var ok = document.querySelector('button[data-bb-handler="ok"], #btn_ok, .bootbox-accept');
                                        if (ok) ok.click();
                                    }, 350);
                                    window.EcutAndroidBridge.onGrabSuccess(tg.code, '已自动触发选课提交！');
                                    matched = true;
                                    return;
                                }
                            }
                        }
                    }
                    if (!matched) {
                        window.EcutAndroidBridge.onGrabEvent('本轮巡检完成（共扫描 ' + rows.length + ' 条），暂无空余名额', 'INFO', null);
                    }
                }, 500);
            } catch (e) {
                window.EcutAndroidBridge.onGrabEvent('抢课脚本异常: ' + e.message, 'ERROR', null);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Pingjiao (N401605)

    @discardableResult
    func openPingjiaoPage(route: NetworkRoute) -> Bool {
        if let base = detectedJwglxtBase {
            loadUrl("\(base)/xspjgl/xspj_cxXspjIndex.html?gnmkdm=N401605&layout=default")
            return true
        }
        let origin = detectedEhallOrigin ?? route.ehallOrigin
        loadUrl("\(origin)/appShow?appId=\(dynamicJwAppId)#ecut_target=pingjiao")
        return false
    }

    func injectPingjiaoListExtractor() {
        let js = """
        (function() {
            try {
                if (window.jQuery && window.jQuery('#tempGrid').length) {
                    try {
                        var curRowNum = window.jQuery('#tempGrid').jqGrid('getGridParam', 'rowNum');
                        if (curRowNum && curRowNum < 500) {
                            window.jQuery('#tempGrid').jqGrid('setGridParam', { rowNum: 500 }).trigger('reloadGrid');
                        }
                    } catch (e) {}
                }
                var tries = 0;
                function readGrid() {
                    tries++;
                    var rows = document.querySelectorAll('#tempGrid tr.jqgrow, #tempGrid tr[id]');
                    if (rows && rows.length > 0) {
                        var list = [];
                        for (var i = 0; i < rows.length; i++) {
                            var r = rows[i];
                            var id = r.getAttribute('id') || ('row_' + i);
                            var getC = function(name) {
                                var td = r.querySelector('td[aria-describedby="tempGrid_' + name + '"]');
                                return td ? td.textContent.trim() : '';
                            };
                            var kcmc = getC('kcmc') || getC('kch');
                            if (!kcmc) {
                                var tds = r.querySelectorAll('td');
                                if (tds.length >= 4) kcmc = (tds[2].textContent || '').trim();
                            }
                            if (!kcmc) continue;
                            var teacher = getC('jzgmc') || getC('xm') || getC('jsxm') || '';
                            var status = getC('tjztmc') || getC('pjzt') || '';
                            if (!status) {
                                var txt = r.textContent || '';
                                if (txt.indexOf('已提交') >= 0) status = '已提交';
                                else if (txt.indexOf('已评') >= 0) status = '已评';
                                else if (txt.indexOf('保存') >= 0) status = '未提交';
                                else status = '未评';
                            }
                            var category = getC('pjlxmc') || getC('kcxzmc') || '学生教学评价';
                            list.push({ id: id, courseName: kcmc, teacherName: teacher || '授课教师', category: category, status: status });
                        }
                        if (list.length > 0) {
                            window.EcutAndroidBridge.onPingjiaoListJson(JSON.stringify(list));
                            return;
                        }
                    }
                    if (tries < 12) setTimeout(readGrid, 500);
                    else window.EcutAndroidBridge.onPingjiaoResult('当前教务评教列表为空，可能尚未到评教时间', 0);
                }
                setTimeout(readGrid, 600);
            } catch (e) {
                window.EcutAndroidBridge.onPingjiaoResult('读取评教列表异常: ' + e.message, 0);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    func selectPingjiaoRowInWeb(_ rowId: String) {
        let qId = escapeJsQuoted(rowId)
        let js = """
        (function() {
            try {
                var row = document.getElementById(\(qId));
                if (row) {
                    row.click();
                    window.EcutAndroidBridge.onPingjiaoResult('已选中教务评教项，正在加载评价问卷…', -1);
                }
            } catch (e) {}
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    func executeDomPingjiaoFill(mixMode: Bool, onlyText: Bool, praiseText: String) {
        let qPraise = escapeJsQuoted(praiseText)
        let mixFlag = mixMode ? "true" : "false"
        let onlyTextFlag = onlyText ? "true" : "false"
        let js = """
        (function() {
            try {
                var filledRadios = 0;
                if (!\(onlyTextFlag)) {
                    var radios = document.querySelectorAll('input.radio-pjf, input[type="radio"]');
                    var groups = {};
                    var order = [];
                    for (var i = 0; i < radios.length; i++) {
                        var n = radios[i].name || ('g_' + i);
                        if (!groups[n]) { groups[n] = []; order.push(n); }
                        groups[n].push(radios[i]);
                    }
                    var pick = \(mixFlag) && order.length > 0 ? Math.floor(Math.random() * order.length) : -1;
                    for (var g = 0; g < order.length; g++) {
                        var opts = groups[order[g]];
                        var idx = (\(mixFlag) && g === pick) ? 1 : 0;
                        var el = opts[Math.min(idx, opts.length - 1)];
                        if (el && !el.checked) el.click();
                        filledRadios++;
                    }
                }
                var tas = document.querySelectorAll('textarea');
                var filledTas = 0;
                for (var t = 0; t < tas.length; t++) {
                    var ta = tas[t];
                    if (ta.disabled || ta.readOnly) continue;
                    ta.value = \(qPraise);
                    ta.dispatchEvent(new Event('input', { bubbles: true }));
                    ta.dispatchEvent(new Event('change', { bubbles: true }));
                    filledTas++;
                }
                if (filledRadios > 0 || filledTas > 0) {
                    window.scrollTo({ top: document.body.scrollHeight, behavior: 'smooth' });
                    window.EcutAndroidBridge.onPingjiaoResult('已填入 ' + filledRadios + ' 道评价题 · ' + filledTas + ' 处评语', filledRadios + filledTas);
                } else {
                    window.EcutAndroidBridge.onPingjiaoResult('未检测到可填写的评教题目，请先点选一门课程', 0);
                }
            } catch (e) {
                window.EcutAndroidBridge.onPingjiaoResult('评教填充异常: ' + e.message, 0);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    func clickPingjiaoSaveOrSubmit(isFinalSubmit: Bool) {
        let selector = isFinalSubmit ? "#btn_xspj_tj" : "#btn_xspj_bc"
        let label = isFinalSubmit ? "提交" : "保存"
        let js = """
        (function() {
            try {
                var btn = document.querySelector('\(selector)');
                if (btn) {
                    btn.click();
                    setTimeout(function() {
                        var ok = document.querySelector('#btn_ok, button[data-bb-handler="ok"]');
                        if (ok) ok.click();
                    }, 450);
                    window.EcutAndroidBridge.onPingjiaoResult('已点击教务评教「\(label)」按钮', 1);
                } else {
                    window.EcutAndroidBridge.onPingjiaoResult('未找到「\(label)」按钮，请先选中课程', 0);
                }
            } catch (e) {
                window.EcutAndroidBridge.onPingjiaoResult('操作异常: ' + e.message, 0);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Academic Progress (N105515)

    @discardableResult
    func fetchAcademicProgress() -> Bool {
        guard let base = detectedJwglxtBase else { return false }
        pendingAcademicProgress = true
        let url = "\(base)/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515&layout=default"
        if currentLoadedUrl.lowercased().contains("/xsxy/xsxyqk") {
            pendingAcademicProgress = false
            injectAcademicProgressScraper()
        } else {
            loadUrl(url)
        }
        return true
    }

    private func injectAcademicProgressScraper() {
        let js = """
        (function() {
            try {
                var tries = 0;
                var lastRowCount = -1;
                var stableTicks = 0;
                var clickedMore = false;
                var triggeredLoadKc = false;

                function parseIntFrom(str, regex) {
                    var m = str.match(regex);
                    return m ? parseInt(m[1], 10) : -1;
                }

                function getNodeId(p, idx) {
                    var titleDiv = p.closest ? p.closest('.title, [xfyqjd_id]') : p.parentElement;
                    var id = (titleDiv && titleDiv.getAttribute('xfyqjd_id')) || p.getAttribute('xfyqjd_id') || '';
                    if (!id && p.id && p.id.charAt(0) === 'p' && p.id.length > 2) id = p.id.substring(1);
                    return id || ('node_' + idx);
                }

                function getParentId(p) {
                    var li = p.closest ? p.closest('li') : null;
                    return (li && li.getAttribute('fxfyqjd_id')) || p.getAttribute('fxfyqjd_id') || '';
                }

                function countRows() {
                    var tbodies = document.querySelectorAll('tbody[id^="tbody"]');
                    var total = 0;
                    for (var i = 0; i < tbodies.length; i++) total += tbodies[i].querySelectorAll('tr').length;
                    return total;
                }

                function parseStatusFromRow(tr, statusTd, scoreStr, cjxnStr) {
                    var iconHtml = (statusTd ? (statusTd.innerHTML || '') : '') + ' ' + (tr.className || '');
                    var iconTitle = '';
                    if (statusTd) {
                        var titled = statusTd.querySelector('[title]');
                        if (titled) iconTitle = titled.getAttribute('title') || '';
                        iconTitle += ' ' + (statusTd.getAttribute('title') || '') + ' ' + (statusTd.textContent || '');
                    }
                    var combined = (iconHtml + ' ' + iconTitle).trim();
                    if (combined.indexOf('tjxk4') >= 0 || combined.indexOf('已修') >= 0 || combined.indexOf('修读通过') >= 0 || (combined.indexOf('通过') >= 0 && combined.indexOf('未通过') < 0)) return 'PASSED';
                    if (combined.indexOf('tjxk1') >= 0 || combined.indexOf('在修') >= 0 || combined.indexOf('在读') >= 0 || combined.indexOf('已选') >= 0) return 'IN_PROGRESS';
                    if (combined.indexOf('tjxk2') >= 0 || combined.indexOf('未过') >= 0 || combined.indexOf('未通过') >= 0 || combined.indexOf('不及格') >= 0) return 'FAILED';
                    if (combined.indexOf('tjxk5') >= 0 || combined.indexOf('替代') >= 0 || combined.indexOf('替换') >= 0) return 'REPLACED';
                    if (combined.indexOf('tjxk3') >= 0 || combined.indexOf('未修') >= 0) return 'UNTAKEN';
                    var sc = (scoreStr || '').trim();
                    if (sc) {
                        var num = parseFloat(sc);
                        if (!isNaN(num)) return num >= 60 ? 'PASSED' : 'FAILED';
                        if (sc.indexOf('不及格') >= 0 || sc.indexOf('不合格') >= 0 || sc.indexOf('不通过') >= 0) return 'FAILED';
                        if (sc.indexOf('优') >= 0 || sc.indexOf('良') >= 0 || sc.indexOf('中') >= 0 || sc.indexOf('及格') >= 0 || sc.indexOf('合格') >= 0 || sc.indexOf('通过') >= 0) return 'PASSED';
                    }
                    if (cjxnStr && cjxnStr.trim().length >= 4) return 'IN_PROGRESS';
                    return 'UNTAKEN';
                }

                function mapTableColumns(table) {
                    var map = { status: 0, cjxn: 1, xq: 2, kch: 3, kcmc: 5, kcxz: 7, xf: 8, zdcj: 10, jd: 11, cj: 12, jyxdxn: 15, jyxdxq: 16 };
                    if (!table) return map;
                    var headRows = table.querySelectorAll('thead tr');
                    if (!headRows || headRows.length === 0) return map;
                    var ths = headRows[headRows.length - 1].querySelectorAll('th');
                    if (!ths || ths.length < 4) return map;
                    var foundKcmc = -1, xqCount = 0;
                    for (var i = 0; i < ths.length; i++) {
                        var h = (ths[i].textContent || '').replace(/\\s+/g, '').trim();
                        if (!h) continue;
                        if (h.indexOf('修读状态') >= 0 || h === '状态') map.status = i;
                        else if (h.indexOf('成绩学年') >= 0) map.cjxn = i;
                        else if (h.indexOf('建议修读学年') >= 0) map.jyxdxn = i;
                        else if (h === '学期') { if (xqCount === 0) map.xq = i; else map.jyxdxq = i; xqCount++; }
                        else if (h === '课程' || h.indexOf('课程号') >= 0 || h.indexOf('课程代码') >= 0) map.kch = i;
                        else if (h.indexOf('课程名称') >= 0 || h === '课程名') { map.kcmc = i; foundKcmc = i; }
                        else if (h.indexOf('课程性质') >= 0) map.kcxz = i;
                        else if (h === '学分') map.xf = i;
                        else if (h.indexOf('最大成绩') >= 0) map.zdcj = i;
                        else if (h === '绩点') map.jd = i;
                        else if (h === '成绩') map.cj = i;
                    }
                    if (foundKcmc < 0 && ths.length <= 6) map.kcmc = 0;
                    return map;
                }

                function scrape() {
                    tries++;
                    var alertEl = document.querySelector('#alertBox, .alert-info, #xsxyqk_alert');
                    var summaryText = alertEl ? (alertEl.innerText || alertEl.textContent || '').replace(/\\s+/g, ' ').trim() : '';
                    var titles = document.querySelectorAll('ul.treeview p.title1, .treeview p.title1, p.title1');
                    if ((!titles || titles.length === 0) && tries < 16) { setTimeout(scrape, 450); return; }
                    if (!titles || titles.length === 0) {
                        window.EcutAndroidBridge.onAcademicProgressFail('未检测到学业情况页面内容，请确认已正常登录教务');
                        return;
                    }
                    var rowCount = countRows();
                    if (rowCount === 0 && tries === 3 && !triggeredLoadKc && typeof window.loadKc === 'function') {
                        triggeredLoadKc = true;
                        try { window.loadKc(); } catch (e) {}
                    }
                    if (rowCount === 0 && tries === 5 && !clickedMore) {
                        clickedMore = true;
                        var mores = document.querySelectorAll('ul.treeview a.more, .treeview a.more');
                        for (var m = 0; m < mores.length; m++) { try { mores[m].click(); } catch (e) {} }
                    }
                    if (rowCount === 0 && tries < 18) { setTimeout(scrape, 450); return; }
                    if (rowCount > 0) {
                        if (rowCount === lastRowCount) stableTicks++;
                        else { lastRowCount = rowCount; stableTicks = 0; }
                        if (stableTicks < 1 && tries < 20) { setTimeout(scrape, 400); return; }
                    }

                    var gpaMatch = summaryText.match(/(?:平均学分绩点|绩点)[^0-9]*([0-9]+(?:\\.[0-9]+)?)/);
                    var officialGpa = gpaMatch ? gpaMatch[1] : '';
                    var rootUl = document.querySelector('ul.treeview');
                    var nodes = [];

                    for (var i = 0; i < titles.length; i++) {
                        var p = titles[i];
                        var nid = getNodeId(p, i);
                        var pid = getParentId(p);
                        var rawText = (p.innerText || p.textContent || '').replace(/\\s+/g, ' ').trim();
                        if (!rawText) continue;

                        var req = parseFloat(p.getAttribute('yqzdxf') || '0') || 0;
                        var earn = parseFloat(p.getAttribute('yxxf') || '0') || 0;
                        if (req === 0) {
                            var reqM = rawText.match(/要求学分[：:]\\s*([0-9]+(?:\\.[0-9]+)?)/);
                            if (reqM) req = parseFloat(reqM[1]) || 0;
                        }
                        if (earn === 0) {
                            var earnM = rawText.match(/(?:获得学分|已[修获得]学分)[：:]\\s*([0-9]+(?:\\.[0-9]+)?)/);
                            if (earnM) earn = parseFloat(earnM[1]) || 0;
                        }
                        var sftg = (p.getAttribute('sftg') || '').trim();

                        var cleanTitle = rawText
                            .replace(/要求学分[\\s\\S]*$/, '')
                            .replace(/要求门次[\\s\\S]*$/, '')
                            .replace(/共[（(]\\s*\\d+\\s*[)）]门[\\s\\S]*$/, '')
                            .replace(/[（(]?尚无数据信息[)）]?/g, '')
                            .replace(/\\(.*?(?:要求|最低|已获).*?\\)/g, '')
                            .trim() || rawText;

                        var depth = 0;
                        var cur = p.parentElement;
                        while (cur && cur !== rootUl && cur !== document.body) {
                            if (cur.tagName === 'UL') depth++;
                            cur = cur.parentElement;
                        }

                        var courses = [];
                        var tb = document.getElementById('tbody' + nid);
                        if (!tb) {
                            var kcxx = document.getElementById('kcxx' + nid);
                            if (kcxx) tb = kcxx.querySelector('tbody');
                        }
                        if (tb) {
                            var table = tb.closest ? tb.closest('table') : tb.parentElement;
                            var col = mapTableColumns(table);
                            var trs = tb.querySelectorAll('tr');
                            for (var r = 0; r < trs.length; r++) {
                                var tr = trs[r];
                                var tds = tr.querySelectorAll('td');
                                if (!tds || tds.length < 3) continue;
                                var txtAt = function(idx) {
                                    if (idx < 0 || idx >= tds.length) return '';
                                    return (tds[idx].innerText || tds[idx].textContent || '').replace(/\\s+/g, ' ').trim();
                                };
                                var cName = txtAt(col.kcmc);
                                if (!cName && tds.length > 5) cName = txtAt(5);
                                if (!cName || cName === '课程名称' || cName === '课程名' || cName === '项目类别' || cName === '证书名称') continue;
                                var cCode = txtAt(col.kch);
                                var cNature = txtAt(col.kcxz);
                                var cCredit = parseFloat(txtAt(col.xf)) || 0;
                                var cMaxScore = txtAt(col.zdcj);
                                var cScore = cMaxScore || txtAt(col.cj);
                                var cGp = txtAt(col.jd);
                                var cjxn = txtAt(col.cjxn);
                                var xq = txtAt(col.xq);
                                var jyxdxn = txtAt(col.jyxdxn);
                                var jyxdxq = txtAt(col.jyxdxq);
                                var cTerm = cjxn ? (xq ? (cjxn + ' 第' + xq + '学期') : cjxn) : (jyxdxn ? (jyxdxq ? ('建议 ' + jyxdxn + '-' + jyxdxq) : ('建议 ' + jyxdxn)) : '');
                                var status = parseStatusFromRow(tr, tds[col.status] || tds[0], cScore, cjxn);
                                courses.push({ code: cCode, name: cName, credit: cCredit, nature: cNature, status: status, score: cScore, gp: cGp, term: cTerm });
                            }
                        }

                        var xfztEl = document.getElementById('xfzt' + nid);
                        var xfztCls = xfztEl ? (xfztEl.className || '') : '';
                        var isNodePassed = (sftg === '1' || sftg === '是' || xfztCls.indexOf('zt33') >= 0 || xfztCls.indexOf('zt32') >= 0 || (req > 0 && earn >= req));

                        nodes.push({ id: nid, parentId: pid, title: cleanTitle, req: req, earn: earn, passed: isNodePassed, depth: depth, courses: courses });
                    }

                    window.EcutAndroidBridge.onAcademicProgressJson(JSON.stringify({
                        officialGpa: officialGpa,
                        summaryText: summaryText,
                        plannedTotal: parseIntFrom(summaryText, /计划总课程\\s*(\\d+)/),
                        plannedPassed: parseIntFrom(summaryText, /(?:计划内|门)?\\s*通过\\s*(\\d+)/),
                        plannedFailed: parseIntFrom(summaryText, /未通过\\s*(\\d+)/),
                        plannedUntaken: parseIntFrom(summaryText, /未修\\s*(\\d+)/),
                        plannedInProgress: parseIntFrom(summaryText, /在读\\s*(\\d+)/),
                        nodes: nodes
                    }));
                }
                setTimeout(scrape, 650);
            } catch (e) {
                window.EcutAndroidBridge.onAcademicProgressFail('解析学业进度异常: ' + e.message);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Empty Classrooms (N2155)

    @discardableResult
    func loadEmptyClassroomMeta() -> Bool {
        guard let base = detectedJwglxtBase else { return false }
        pendingEmptyRoomMeta = true
        let url = "\(base)/cdjy/cdjy_cxKxcdlb.html?gnmkdm=N2155&layout=default"
        if currentLoadedUrl.lowercased().contains("/cdjy/cdjy_cxkxcdlb") {
            pendingEmptyRoomMeta = false
            injectEmptyRoomMetaExtractor()
        } else {
            loadUrl(url)
        }
        return true
    }

    func changeEmptyClassroomCampus(_ campusId: String) {
        guard let base = detectedJwglxtBase else { return }
        if !currentLoadedUrl.lowercased().contains("/cdjy/cdjy_cxkxcdlb") {
            pendingCampusChange = campusId
            loadUrl("\(base)/cdjy/cdjy_cxKxcdlb.html?gnmkdm=N2155&layout=default")
            return
        }
        executeCampusChangeOnPage(campusId)
    }

    @discardableResult
    func queryEmptyClassrooms(
        xnm: String,
        xqm: String,
        campusId: String,
        buildingId: String,
        categoryId: String,
        week: Int,
        dayOfWeek: Int,
        sections: [Int],
        keyword: String
    ) -> Bool {
        guard let base = detectedJwglxtBase else { return false }
        let query = PendingEmptyRoomQuery(
            xnm: xnm, xqm: xqm, campusId: campusId, buildingId: buildingId,
            categoryId: categoryId, week: week, dayOfWeek: dayOfWeek, sections: sections, keyword: keyword
        )
        let curOrigin = extractOrigin(currentLoadedUrl)
        let targetOrigin = extractOrigin(base)
        if curOrigin == nil || curOrigin != targetOrigin {
            pendingEmptyRoomQuery = query
            loadUrl("\(base)/cdjy/cdjy_cxKxcdlb.html?gnmkdm=N2155&layout=default")
            return true
        }
        executeEmptyRoomQueryOnPage(query)
        return true
    }

    private func injectEmptyRoomMetaExtractor() {
        let js = """
        (function() {
            try {
                var tries = 0;
                function extract() {
                    tries++;
                    var xqhEl = document.querySelector('#xqh_id');
                    if (!xqhEl && tries < 12) { setTimeout(extract, 350); return; }
                    function readSelect(sel) {
                        var el = document.querySelector(sel);
                        if (!el) return [];
                        var out = [];
                        var opts = el.querySelectorAll('option');
                        for (var i = 0; i < opts.length; i++) {
                            var v = (opts[i].value || '').trim();
                            var l = (opts[i].textContent || '').replace(/\\s+/g, ' ').trim();
                            if (!l || l.indexOf('请选择') >= 0) continue;
                            out.push({ value: v, label: l });
                        }
                        return out;
                    }
                    var dmEl = document.querySelector('#dm_cx');
                    var dmVal = dmEl ? (dmEl.value || '') : '';
                    var dmLabel = (dmEl && dmEl.selectedIndex >= 0 && dmEl.options[dmEl.selectedIndex])
                        ? (dmEl.options[dmEl.selectedIndex].textContent || '').trim() : '';
                    var parts = dmVal.split('-');
                    var xnm = parts[0] || (document.querySelector('#xnm') ? document.querySelector('#xnm').value : '');
                    var xqm = parts[1] || (document.querySelector('#xqm') ? document.querySelector('#xqm').value : '');
                    var defaultCampus = xqhEl ? (xqhEl.value || '').trim() : '';
                    window.EcutAndroidBridge.onEmptyRoomMetaJson(JSON.stringify({
                        xnm: xnm, xqm: xqm, semesterLabel: dmLabel, defaultCampusId: defaultCampus,
                        campuses: readSelect('#xqh_id'), buildings: readSelect('#lh'), categories: readSelect('#cdlb_id')
                    }));
                }
                setTimeout(extract, 250);
            } catch (e) {
                window.EcutAndroidBridge.onEmptyClassroomsFail('读取空教室筛选参数失败: ' + e.message);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    private func executeCampusChangeOnPage(_ campusId: String) {
        let qCampus = escapeJsQuoted(campusId)
        let js = """
        (function() {
            try {
                function readLhList() {
                    var lh = document.querySelector('#lh');
                    var out = [];
                    if (lh) {
                        var opts = lh.querySelectorAll('option');
                        for (var i = 0; i < opts.length; i++) {
                            var v = (opts[i].value || '').trim();
                            var l = (opts[i].textContent || '').replace(/\\s+/g, ' ').trim();
                            if (!l || l.indexOf('请选择') >= 0 || l === '全部') continue;
                            out.push({ value: v, label: l });
                        }
                    }
                    return out;
                }
                var beforeSig = JSON.stringify(readLhList());
                var el = document.querySelector('#xqh_id');
                if (el) {
                    el.value = \(qCampus);
                    el.dispatchEvent(new Event('change', { bubbles: true }));
                    if (window.jQuery) {
                        try { window.jQuery('#xqh_id').val(\(qCampus)).trigger('change').trigger('chosen:updated'); } catch (e) {}
                    }
                }
                var polls = 0;
                function waitBuildings() {
                    polls++;
                    var cur = readLhList();
                    var curSig = JSON.stringify(cur);
                    if ((curSig !== beforeSig && cur.length > 0) || polls >= 10) {
                        window.EcutAndroidBridge.onEmptyRoomBuildingsJson(curSig);
                    } else {
                        setTimeout(waitBuildings, 220);
                    }
                }
                setTimeout(waitBuildings, 350);
            } catch (e) {
                window.EcutAndroidBridge.onEmptyRoomBuildingsJson('[]');
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    private func executeEmptyRoomQueryOnPage(_ q: PendingEmptyRoomQuery) {
        guard let base = detectedJwglxtBase else { return }
        let queryUrl = escapeJsQuoted("\(base)/cdjy/cdjy_cxKxcdlb.html?doType=query&gnmkdm=N2155&sf_request_type=ajax")
        let clampedWeek = min(max(q.week, 1), 30)
        let clampedDay = min(max(q.dayOfWeek, 1), 7)
        let zcdMask = 1 << (clampedWeek - 1)
        let maskVal = q.sections.filter { (1...12).contains($0) }.reduce(0) { $0 | (1 << ($1 - 1)) }
        let jcdMask = maskVal == 0 ? 3 : maskVal

        let js = """
        (function() {
            try {
                var params = new URLSearchParams();
                params.append('xqh_id', \(escapeJsQuoted(q.campusId)));
                params.append('xnm', \(escapeJsQuoted(q.xnm)));
                params.append('xqm', \(escapeJsQuoted(q.xqm)));
                params.append('cdlb_id', \(escapeJsQuoted(q.categoryId)));
                params.append('cdejlb_id', '');
                params.append('qszws', '');
                params.append('jszws', '');
                params.append('cdmc', \(escapeJsQuoted(q.keyword)));
                params.append('lh', \(escapeJsQuoted(q.buildingId)));
                params.append('jyfs', '0');
                params.append('cdjylx', '');
                params.append('sfbhkc', '');
                params.append('zcd', String(\(zcdMask)));
                params.append('xqj', String(\(clampedDay)));
                params.append('jcd', String(\(jcdMask)));
                params.append('_search', 'false');
                params.append('nd', String(Date.now()));
                params.append('queryModel.showCount', '1000');
                params.append('queryModel.currentPage', '1');
                params.append('queryModel.sortName', 'cdbh ');
                params.append('queryModel.sortOrder', 'asc');
                params.append('time', '0');

                fetch(\(queryUrl), {
                    method: 'POST',
                    credentials: 'include',
                    headers: {
                        'accept': 'application/json, text/javascript, */*; q=0.01',
                        'content-type': 'application/x-www-form-urlencoded;charset=UTF-8',
                        'x-requested-with': 'XMLHttpRequest'
                    },
                    body: params.toString()
                }).then(function(res) {
                    if (res.status === 901 || res.status === 401 || res.status === 403) {
                        throw new Error('登录状态已过期，请重新登录教务');
                    }
                    return res.text();
                }).then(function(txt) {
                    var t = String(txt || '').trim();
                    if (t && t.charAt(0) === '{') {
                        window.EcutAndroidBridge.onEmptyClassroomsJson(t);
                    } else {
                        window.EcutAndroidBridge.onEmptyClassroomsFail('教务会话可能已过期，请重新进入教务后再查');
                    }
                }).catch(function(err) {
                    window.EcutAndroidBridge.onEmptyClassroomsFail('查询空闲教室失败: ' + (err && err.message ? err.message : '网络异常'));
                });
            } catch (e) {
                window.EcutAndroidBridge.onEmptyClassroomsFail('查询空闲教室异常: ' + e.message);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Official Transcript PDF (N558020)

    private func logPdfDebug(_ message: String) {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss.SSS"
        let line = "[\(fmt.string(from: Date()))] \(message)"
        print("[ECUT_PDF_DEBUG] \(line)")
        onTranscriptDebugLog?(line)
    }

    @discardableResult
    func fetchOfficialTranscriptPdf(isA3: Bool, formatLabel: String = "中文成绩单") -> Bool {
        guard let base = detectedJwglxtBase else {
            logPdfDebug("ABORT: detectedJwglxtBase == nil")
            return false
        }
        let cleanFmt = formatLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "中文成绩单" : formatLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingTranscriptRequest = (isA3, cleanFmt)
        activeTranscriptDownloadA3 = isA3
        activeTranscriptFormatLabel = cleanFmt
        isTranscriptCapturing = true
        let url = "\(base)/bysxxcx/xscjzbdy_cxXscjzbdyIndex.html?gnmkdm=N558020&layout=default"
        logPdfDebug("START fetchOfficialTranscriptPdf isA3=\(isA3) fmt=\(cleanFmt) curUrl=\(currentLoadedUrl)")
        if currentLoadedUrl.lowercased().contains("/bysxxcx/xscjzbdy") {
            pendingTranscriptRequest = nil
            injectTranscriptPdfTrigger(isA3: isA3, formatLabel: cleanFmt)
        } else {
            logPdfDebug("NAVIGATE -> \(url)")
            loadUrl(url)
        }
        return true
    }

    func openOfficialTranscriptWebPage() {
        guard let base = detectedJwglxtBase else { return }
        isTranscriptCapturing = true
        loadUrl("\(base)/bysxxcx/xscjzbdy_cxXscjzbdyIndex.html?gnmkdm=N558020&layout=default")
    }

    private func resolveEcutGsdygxCode(_ formatLabel: String) -> String {
        let norm = formatLabel
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
        if norm.contains("毕业成绩单(中文归档)") { return "10405-zw-gdmrgsBy" }
        if norm.contains("毕业成绩单(中文)") { return "10405-zw-mrgsBy" }
        if norm.contains("中文成绩单(归档)") { return "10405-zw-gdmrgs" }
        if norm.contains("英文成绩表(归档新)") { return "10405-yw-gdnmrgs" }
        if norm.contains("英文成绩表(新)") { return "10405-yw-nmrgs" }
        if norm.contains("英文成绩单(归档)") { return "10405-yw-gdmrgs" }
        if norm.contains("英文成绩单") { return "10405-yw-mrgs" }
        return "10405-zw-mrgs"
    }

    private func injectTranscriptPdfTrigger(isA3: Bool, formatLabel: String) {
        let btnSelector = isA3 ? "#btn_a3dy" : "#btn_dy"
        let label = isA3 ? "A3" : "A4"
        let gsdygxCode = resolveEcutGsdygxCode(formatLabel)
        let qFormat = escapeJsQuoted(formatLabel)
        let qGsdygx = escapeJsQuoted(gsdygxCode)
        let isA3Flag = isA3 ? "true" : "false"

        let js = """
        (function() {
            try {
                var reported = false;
                var isA3Flag = \(isA3Flag);
                var wantFormat = \(qFormat);
                var wantGsdygx = \(qGsdygx);
                var modalPrintClicked = false;
                var modalSelectApplied = false;
                var modalFoundAt = 0;

                function getJwBaseUrl() {
                    var p = (window._path || '/jwglxt').replace(/\\/+$/, '');
                    return window.location.origin + p;
                }

                function normalizePdfUrl(rawUrl) {
                    var u = String(rawUrl || '').trim();
                    if (!u) return '';
                    if ((u.charAt(0) === '"' && u.charAt(u.length - 1) === '"') ||
                        (u.charAt(0) === "'" && u.charAt(u.length - 1) === "'")) {
                        u = u.slice(1, -1).trim();
                    }
                    if (!u || u.indexOf('javascript:') === 0 || u === 'about:blank') return '';
                    if (u.indexOf('#') >= 0 && u.toLowerCase().indexOf('.pdf') >= 0) {
                        var hParts = u.split('#');
                        for (var hi = 0; hi < hParts.length; hi++) {
                            if (hParts[hi].toLowerCase().indexOf('.pdf') >= 0) { u = hParts[hi].trim(); break; }
                        }
                    }
                    u = u.replace(/\\\\\\//g, '/');

                    var absUrl = u;
                    var lowerU = u.toLowerCase();
                    var jwBase = getJwBaseUrl();
                    if (/^https?:\\/\\//i.test(u)) {
                        absUrl = u;
                    } else if (u.charAt(0) === '/') {
                        if (lowerU.indexOf('/templete/') === 0 || lowerU.indexOf('/scoreprint/') === 0) absUrl = jwBase + u;
                        else absUrl = window.location.origin + u;
                    } else if (lowerU.indexOf('templete/') === 0 || lowerU.indexOf('scoreprint/') === 0 || lowerU.indexOf('kscj/') === 0) {
                        absUrl = jwBase + '/' + u;
                    } else {
                        try { absUrl = new URL(u, window.location.href).href; } catch (e) {}
                    }

                    try {
                        var parsed = new URL(absUrl);
                        if (window.location.hostname.indexOf('atrust') >= 0) {
                            if (parsed.hostname === '172.20.130.13') {
                                absUrl = window.location.origin + parsed.pathname + parsed.search;
                                parsed = new URL(absUrl);
                            } else if (parsed.hostname === '172.20.130.4' && parsed.port === '8080') {
                                var atrustSuffix = window.location.hostname.split('.').slice(1).join('.') || 'atrust.ecut.edu.cn';
                                absUrl = 'https://172-20-130-4-8080.' + atrustSuffix + parsed.pathname + parsed.search;
                                parsed = new URL(absUrl);
                            }
                        }
                        if (parsed.pathname.toLowerCase().indexOf('viewer.html') >= 0 && parsed.searchParams.get('file')) {
                            absUrl = normalizePdfUrl(decodeURIComponent(parsed.searchParams.get('file')));
                        } else if (parsed.pathname.toLowerCase().indexOf('reportserver') >= 0 && !parsed.searchParams.get('format')) {
                            parsed.searchParams.set('format', 'pdf');
                            absUrl = parsed.href;
                        }
                    } catch (e) {}
                    return absUrl;
                }

                function inspectResponseTextForPdfUrl(txt) {
                    if (!txt || typeof txt !== 'string') return '';
                    var t = txt.trim().replace(/\\\\\\//g, '/');
                    if (!t) return '';
                    var mPdf = t.match(/((?:https?:\\/\\/|\\/)?[^\\s"'<>#\\\\]+\\.pdf(?:\\?[^\\s"'<>#\\\\]*)?)/i);
                    if (mPdf && mPdf[1]) return mPdf[1];
                    if (t.indexOf('#') >= 0) {
                        var parts = t.split('#');
                        for (var p = 0; p < parts.length; p++) {
                            var pl = parts[p].toLowerCase();
                            if (pl.indexOf('.pdf') >= 0 || pl.indexOf('templete/') >= 0 || pl.indexOf('webreport') >= 0) return parts[p].trim();
                        }
                    }
                    var m2 = t.match(/["']?((?:https?:\\/\\/|\\/)?[^\\s"'<>#\\\\]*(?:WebReport\\/ReportServer|templete\\/scorePrint\\/)[^\\s"'<>#\\\\]*)["']?/i);
                    if (m2 && m2[1]) return m2[1];
                    return '';
                }

                function sendBlobIfPdf(blob, fallbackUrl) {
                    var bSize = blob ? blob.size : 0;
                    window.EcutAndroidBridge.onTranscriptDebugLog('JS sendBlobIfPdf size=' + bSize + ' type=' + (blob ? blob.type : '') + ' url=' + (fallbackUrl || ''));
                    if (!blob || blob.size < 256) {
                        if (fallbackUrl) window.EcutAndroidBridge.onTranscriptPdfUrl(fallbackUrl, isA3Flag);
                        return;
                    }
                    var headSlice = blob.slice(0, 64);
                    var checkReader = new FileReader();
                    checkReader.onloadend = function() {
                        var headStr = String(checkReader.result || '');
                        if (headStr.indexOf('%PDF') >= 0) {
                            window.EcutAndroidBridge.onTranscriptDebugLog('JS sendBlobIfPdf -> detected %PDF! reading base64...');
                            var fullReader = new FileReader();
                            fullReader.onloadend = function() {
                                window.EcutAndroidBridge.onTranscriptPdfBase64(String(fullReader.result || ''), isA3Flag);
                            };
                            fullReader.readAsDataURL(blob);
                        } else {
                            var txtReader = new FileReader();
                            txtReader.onloadend = function() {
                                var fullTxt = String(txtReader.result || '');
                                window.EcutAndroidBridge.onTranscriptDebugLog('JS blob NOT %PDF! snippet=' + fullTxt.replace(/\\s+/g, ' ').slice(0, 180));
                                var embedded = inspectResponseTextForPdfUrl(fullTxt);
                                if (embedded) {
                                    var nextAbs = normalizePdfUrl(embedded);
                                    window.EcutAndroidBridge.onTranscriptDebugLog('JS extracted embedded URL=' + nextAbs);
                                    if (nextAbs && nextAbs !== fallbackUrl) {
                                        window.EcutAndroidBridge.onTranscriptPdfUrl(nextAbs, isA3Flag);
                                        return;
                                    }
                                }
                                if (fallbackUrl) window.EcutAndroidBridge.onTranscriptPdfUrl(fallbackUrl, isA3Flag);
                                else window.EcutAndroidBridge.onTranscriptPdfFail('教务系统返回非 PDF 页面，请打开教务原页打印');
                            };
                            txtReader.readAsText(blob.slice(0, 32768));
                        }
                    };
                    checkReader.readAsText(headSlice);
                }

                function reportUrl(rawUrl, srcTag) {
                    if (reported || !rawUrl) return;
                    var absUrl = normalizePdfUrl(rawUrl);
                    window.EcutAndroidBridge.onTranscriptDebugLog('JS reportUrl(' + (srcTag || '?') + ') raw=' + String(rawUrl).slice(0, 120) + ' -> abs=' + String(absUrl).slice(0, 140));
                    if (!absUrl) return;
                    var low = absUrl.toLowerCase();
                    if (low.indexOf('.pdf') < 0 && low.indexOf('templete/scoreprint') < 0 && low.indexOf('reportserver') < 0 && low.indexOf('webreport') < 0 && low.indexOf('viewer.html') < 0) {
                        window.EcutAndroidBridge.onTranscriptDebugLog('JS reportUrl skipped non-PDF candidate: ' + low.slice(0, 100));
                        return;
                    }
                    reported = true;
                    window.__ecutPdfCaptureActive = false;
                    try {
                        var targetOrigin = new URL(absUrl).origin;
                        window.EcutAndroidBridge.onTranscriptDebugLog('JS origin=' + window.location.origin + ' targetOrigin=' + targetOrigin);
                        if (targetOrigin === window.location.origin) {
                            fetch(absUrl, { credentials: 'include' }).then(function(resp) {
                                window.EcutAndroidBridge.onTranscriptDebugLog('JS fetch(absUrl) status=' + resp.status + ' ct=' + (resp.headers.get('content-type') || ''));
                                if (!resp.ok) throw new Error('HTTP ' + resp.status);
                                return resp.blob();
                            }).then(function(blob) {
                                sendBlobIfPdf(blob, absUrl);
                            }).catch(function(ferr) {
                                window.EcutAndroidBridge.onTranscriptDebugLog('JS fetch(absUrl) catch=' + (ferr ? ferr.message : ferr) + ' -> native fallback');
                                window.EcutAndroidBridge.onTranscriptPdfUrl(absUrl, isA3Flag);
                            });
                            return;
                        }
                    } catch (e) {}
                    window.EcutAndroidBridge.onTranscriptPdfUrl(absUrl, isA3Flag);
                }

                window.__ecutPdfCaptureActive = true;
                window.__ecutPdfReportFn = function(u) { reportUrl(u, 'hook'); };
                window.__ecutPdfInspectFn = inspectResponseTextForPdfUrl;

                window.open = function(u) {
                    window.EcutAndroidBridge.onTranscriptDebugLog('JS hook window.open(' + String(u || '').slice(0, 120) + ')');
                    if (u && typeof u === 'string' && window.__ecutPdfCaptureActive) { reportUrl(u, 'window.open'); return window; }
                    return window;
                };

                if (!window.__ecutOrigAnchorClick) {
                    window.__ecutOrigAnchorClick = HTMLAnchorElement.prototype.click;
                    HTMLAnchorElement.prototype.click = function() {
                        try {
                            var href = this.getAttribute('href') || this.href || '';
                            if (window.__ecutPdfCaptureActive && href) {
                                var hl = href.toLowerCase();
                                if (hl.indexOf('.pdf') >= 0 || hl.indexOf('templete/scoreprint') >= 0 || hl.indexOf('reportserver') >= 0) {
                                    if (window.__ecutPdfReportFn) window.__ecutPdfReportFn(href);
                                    return;
                                }
                            }
                        } catch (e) {}
                        return window.__ecutOrigAnchorClick.apply(this, arguments);
                    };
                }

                if (!window.__ecutOrigXhrOpen) {
                    window.__ecutOrigXhrOpen = XMLHttpRequest.prototype.open;
                    window.__ecutOrigXhrSend = XMLHttpRequest.prototype.send;
                    XMLHttpRequest.prototype.open = function(method, url) {
                        this.__ecutUrl = String(url || '');
                        return window.__ecutOrigXhrOpen.apply(this, arguments);
                    };
                    XMLHttpRequest.prototype.send = function(body) {
                        var self = this;
                        var reqUrl = (self.__ecutUrl || '').toLowerCase();
                        if (window.__ecutPdfCaptureActive && (reqUrl.indexOf('xscjzbdy') >= 0 || reqUrl.indexOf('scoreprint') >= 0 || reqUrl.indexOf('dy') >= 0)) {
                            self.addEventListener('load', function() {
                                try {
                                    if (!window.__ecutPdfCaptureActive) return;
                                    var txt = typeof self.responseText === 'string' ? self.responseText : '';
                                    window.EcutAndroidBridge.onTranscriptDebugLog('JS XHR(' + reqUrl.slice(0, 80) + ') len=' + txt.length + ' -> ' + txt.replace(/\\s+/g, ' ').slice(0, 120));
                                    var found = window.__ecutPdfInspectFn ? window.__ecutPdfInspectFn(txt) : '';
                                    if (found && window.__ecutPdfReportFn) window.__ecutPdfReportFn(found);
                                } catch (e) {}
                            });
                        }
                        return window.__ecutOrigXhrSend.call(this, body);
                    };
                }

                if (window.jQuery) {
                    window.jQuery(document).off('ajaxSuccess.ecutPdf').on('ajaxSuccess.ecutPdf', function(evt, xhr, settings) {
                        if (reported || !window.__ecutPdfCaptureActive) return;
                        var respTxt = xhr ? String(xhr.responseText || '') : '';
                        var sUrl = (settings && settings.url) ? String(settings.url) : '';
                        window.EcutAndroidBridge.onTranscriptDebugLog('JS ajaxSuccess(' + sUrl.slice(0, 70) + ') len=' + respTxt.length + ' -> ' + respTxt.replace(/\\s+/g, ' ').slice(0, 120));
                        var found = inspectResponseTextForPdfUrl(respTxt);
                        if (found) reportUrl(found, 'ajaxSuccess');
                    });
                }

                // Hook BOTH HTMLFormElement.prototype.submit and capture-phase DOM submit events (including target="_blank" forms)
                function handleInterceptedForm(formEl) {
                    try {
                        if (!formEl || !window.__ecutPdfCaptureActive) return false;
                        var act = formEl.getAttribute('action') || '';
                        var lowerAct = act.toLowerCase();
                        if (!act || (lowerAct.indexOf('pdf') < 0 && lowerAct.indexOf('webreport') < 0 && lowerAct.indexOf('reportserver') < 0 && lowerAct.indexOf('xscjzbdy') < 0 && lowerAct.indexOf('dy') < 0)) {
                            return false;
                        }
                        var method = (formEl.getAttribute('method') || 'POST').toUpperCase();
                        var absAct = normalizePdfUrl(act);
                        var params = new URLSearchParams();
                        var els = formEl.elements || [];
                        for (var i = 0; i < els.length; i++) {
                            if (els[i].name && !els[i].disabled) {
                                var tp = (els[i].type || '').toLowerCase();
                                if ((tp === 'checkbox' || tp === 'radio') && !els[i].checked) continue;
                                params.append(els[i].name, els[i].value || '');
                            }
                        }
                        if (method === 'GET') {
                            reportUrl(absAct + (absAct.indexOf('?') >= 0 ? '&' : '?') + params.toString());
                            return true;
                        }
                        var formOrigin = '';
                        try { formOrigin = new URL(absAct).origin; } catch (e) {}
                        if (formOrigin === window.location.origin) {
                            reported = true;
                            window.__ecutPdfCaptureActive = false;
                            fetch(absAct, {
                                method: 'POST', credentials: 'include',
                                headers: { 'content-type': 'application/x-www-form-urlencoded;charset=UTF-8' },
                                body: params.toString()
                            }).then(function(resp) {
                                if (!resp.ok) throw new Error('HTTP ' + resp.status);
                                return resp.blob();
                            }).then(function(blob) {
                                sendBlobIfPdf(blob, absAct);
                            }).catch(function() {
                                window.EcutAndroidBridge.onTranscriptPdfUrl(absAct + (absAct.indexOf('?') >= 0 ? '&' : '?') + params.toString(), isA3Flag);
                            });
                            return true;
                        }
                        // For cross-origin POST forms, strip target="_blank" so WKWebView keeps full POST body and hits navigationResponse
                        formEl.removeAttribute('target');
                        return false;
                    } catch (e) {
                        return false;
                    }
                }

                if (!window.__ecutOrigFormSubmit) {
                    window.__ecutOrigFormSubmit = HTMLFormElement.prototype.submit;
                }
                HTMLFormElement.prototype.submit = function() {
                    if (handleInterceptedForm(this)) return;
                    return window.__ecutOrigFormSubmit.apply(this, arguments);
                };
                if (!window.__ecutFormSubmitListener) {
                    window.__ecutFormSubmitListener = true;
                    document.addEventListener('submit', function(ev) {
                        if (ev && ev.target && handleInterceptedForm(ev.target)) {
                            ev.preventDefault();
                            ev.stopPropagation();
                        }
                    }, true);
                }

                function ensureStudentRowSelected() {
                    var selectedId = '';
                    try {
                        if (window.jQuery && window.jQuery('#tabGrid').length) {
                            var $g = window.jQuery('#tabGrid');
                            var selArr = $g.jqGrid('getGridParam', 'selarrrow') || [];
                            var selOne = $g.jqGrid('getGridParam', 'selrow') || '';
                            if (selArr && selArr.length > 0) {
                                selectedId = String(selArr[0]);
                            } else if (selOne) {
                                selectedId = String(selOne);
                            } else {
                                var ids = $g.jqGrid('getDataIDs') || [];
                                if (ids.length > 0) {
                                    $g.jqGrid('setSelection', ids[0], true);
                                    selectedId = String(ids[0]);
                                }
                            }
                        }
                        if (!selectedId) {
                            var cb = document.querySelector('#tabGrid input[type="checkbox"].cbox, .ui-jqgrid-btable input[type="checkbox"]');
                            if (cb) {
                                if (!cb.checked) cb.click();
                                var tr = cb.closest ? cb.closest('tr') : null;
                                if (tr && tr.id) selectedId = String(tr.id);
                            }
                        }
                    } catch (e) {}
                    return selectedId;
                }

                function normFmt(s) {
                    return String(s || '').replace(/\\s+/g, '').replace(/（/g, '(').replace(/）/g, ')');
                }

                function findVisibleModal() {
                    var modals = document.querySelectorAll('.modal, .bootbox');
                    for (var m = modals.length - 1; m >= 0; m--) {
                        var md = modals[m];
                        var st = window.getComputedStyle(md);
                        if (st && st.display !== 'none' && st.visibility !== 'hidden' && md.offsetParent !== null) return md;
                    }
                    return null;
                }

                var findTries = 0;
                function triggerButton() {
                    if (reported) return;
                    findTries++;
                    var existing = findVisibleModal();
                    if (existing) {
                        var closeBtn = existing.querySelector('button.close, .bootbox-close-button, button[data-dismiss="modal"]');
                        if (closeBtn) closeBtn.click();
                    }

                    ensureStudentRowSelected();

                    var btn = document.querySelector('\(btnSelector)');
                    if (!btn) {
                        var allBtns = document.querySelectorAll('button, a.btn, input[type="button"]');
                        for (var b = 0; b < allBtns.length; b++) {
                            var bt = (allBtns[b].textContent || allBtns[b].value || '').replace(/\\s+/g, '');
                            if (isA3Flag && bt.indexOf('A3') >= 0 && bt.indexOf('打印') >= 0) { btn = allBtns[b]; break; }
                            if (!isA3Flag && bt.indexOf('打印') >= 0 && bt.indexOf('A3') < 0) { btn = allBtns[b]; break; }
                        }
                    }
                    if (!btn) btn = document.querySelector('#btn_dy');
                    if (!btn) {
                        if (findTries < 10) {
                            setTimeout(triggerButton, 450);
                            return;
                        }
                        window.__ecutPdfCaptureActive = false;
                        window.EcutAndroidBridge.onTranscriptPdfFail('未找到官方成绩单「\(label) 打印」按钮，请确认已登录正方教务');
                        return;
                    }
                    btn.click();

                    var polls = 0;
                    function watchPdf() {
                        if (reported) return;
                        polls++;
                        var activeModal = findVisibleModal();
                        if (activeModal) {
                            var bodyEl = activeModal.querySelector('.bootbox-body, .modal-body');
                            var bodyTxt = bodyEl ? (bodyEl.textContent || '').replace(/\\s+/g, ' ').trim() : '';
                            var selInModal = activeModal.querySelector('#gsdygx, select[name="gsdygx"], select');

                            // First check if this is an alert modal asking to select a student row (do NOT mistake it for the Print modal!)
                            if (!selInModal && bodyTxt && (bodyTxt.indexOf('请选择') >= 0 || bodyTxt.indexOf('请先选') >= 0 || bodyTxt.indexOf('选择一条') >= 0)) {
                                var okAlert = activeModal.querySelector('button[data-bb-handler="ok"], .btn-primary, .modal-footer button');
                                if (okAlert) okAlert.click();
                                ensureStudentRowSelected();
                                modalPrintClicked = false;
                                modalSelectApplied = false;
                                modalFoundAt = 0;
                                setTimeout(function() { if (!reported && btn) btn.click(); }, 350);
                                if (polls < 36) setTimeout(watchPdf, 500);
                                return;
                            }

                            if (!modalPrintClicked && selInModal && selInModal.options && selInModal.options.length > 0) {
                                if (!modalSelectApplied) {
                                    var targetNorm = normFmt(wantFormat);
                                    var chosenVal = '';
                                    for (var oc = 0; oc < selInModal.options.length; oc++) {
                                        if (selInModal.options[oc].value === wantGsdygx) { chosenVal = selInModal.options[oc].value; break; }
                                    }
                                    if (!chosenVal) {
                                        for (var oi = 0; oi < selInModal.options.length; oi++) {
                                            var ot = normFmt(selInModal.options[oi].textContent || '');
                                            if (ot === targetNorm) { chosenVal = selInModal.options[oi].value; break; }
                                        }
                                    }
                                    if (!chosenVal) {
                                        for (var oj = 0; oj < selInModal.options.length; oj++) {
                                            var ot2 = normFmt(selInModal.options[oj].textContent || '');
                                            if (ot2.indexOf(targetNorm) >= 0 || targetNorm.indexOf(ot2) >= 0) { chosenVal = selInModal.options[oj].value; break; }
                                        }
                                    }
                                    if (chosenVal) {
                                        selInModal.value = chosenVal;
                                        selInModal.dispatchEvent(new Event('change', { bubbles: true }));
                                        if (window.jQuery) {
                                            try { window.jQuery(selInModal).val(chosenVal).trigger('change').trigger('chosen:updated'); } catch (e) {}
                                        }
                                    }
                                    modalSelectApplied = true;
                                    modalFoundAt = polls;
                                } else if (polls > modalFoundAt) {
                                    var modalBtns = activeModal.querySelectorAll('.modal-footer button, button, input[type="button"]');
                                    for (var k = 0; k < modalBtns.length; k++) {
                                        var mb = modalBtns[k];
                                        if (mb.offsetParent === null) continue;
                                        var mt = (mb.textContent || mb.value || '').replace(/\\s+/g, '');
                                        if (mt === '关闭' || mt === '取消' || mt === '×') continue;
                                        if (mt === '打印' || mt === '确定' || mt === '确认' || mt.indexOf('打印') >= 0 || mb.id === 'btn_ok' || mb.getAttribute('data-bb-handler') === 'ok') {
                                            modalPrintClicked = true;
                                            mb.click();
                                            break;
                                        }
                                    }
                                }
                            }
                        }

                        var embeds = document.querySelectorAll('iframe, embed, object, a[href*=".pdf"], a[href*="scorePrint"]');
                        for (var f = 0; f < embeds.length; f++) {
                            var src = embeds[f].getAttribute('src') || embeds[f].getAttribute('data') || embeds[f].getAttribute('href') || '';
                            var ls = src.toLowerCase();
                            if (src && (ls.indexOf('.pdf') >= 0 || ls.indexOf('templete/scoreprint') >= 0 || ls.indexOf('webreport') >= 0 || ls.indexOf('reportserver') >= 0 || ls.indexOf('viewer.html') >= 0)) {
                                reportUrl(src);
                                return;
                            }
                        }

                        if (polls < 36) setTimeout(watchPdf, 500);
                        else if (!reported) {
                            window.__ecutPdfCaptureActive = false;
                            window.EcutAndroidBridge.onTranscriptPdfFail('成绩单 PDF 生成超时，请点击「打开教务打印原页」后勾选表格行并点击打印');
                        }
                    }
                    setTimeout(watchPdf, 450);
                }

                function tryDirectDyListApi(useSelectedId) {
                    if (isA3Flag) {
                        window.EcutAndroidBridge.onTranscriptDebugLog('JS A3 mode -> skip dyList -> triggerButton');
                        setTimeout(triggerButton, 250);
                        return;
                    }
                    var selectedId = useSelectedId ? ensureStudentRowSelected() : '';
                    var dyUrl = getJwBaseUrl() + '/bysxxcx/xscjzbdy_dyList.html?gnmkdm=N558020&sf_request_type=ajax';
                    var body = 'gsdygx=' + encodeURIComponent(wantGsdygx)
                        + '&ids=' + encodeURIComponent(selectedId || '')
                        + '&bdykcxzDms=&cytjkcxzDms=&cytjkclbDms=&cytjkcgsDms='
                        + '&bjgbdykcxzDms=&bjgbdyxxkcxzDms=&djksxmDms=&cjbzmcDms='
                        + '&zdyfsxmDms=&bdymaxcjbzmcDms=&cjdySzxs=&wjlx=pdf';
                    window.EcutAndroidBridge.onTranscriptDebugLog('JS POST dyList useId=' + (!!useSelectedId) + ' idLen=' + (selectedId || '').length + ' gsdygx=' + wantGsdygx);
                    fetch(dyUrl, {
                        method: 'POST', credentials: 'include',
                        headers: {
                            'accept': 'application/json, text/javascript, */*; q=0.01',
                            'content-type': 'application/x-www-form-urlencoded;charset=UTF-8',
                            'x-requested-with': 'XMLHttpRequest'
                        },
                        body: body
                    }).then(function(resp) {
                        var ct = (resp.headers.get('content-type') || '').toLowerCase();
                        window.EcutAndroidBridge.onTranscriptDebugLog('JS dyList resp status=' + resp.status + ' ct=' + ct + ' url=' + resp.url);
                        if (!resp.ok) throw new Error('HTTP ' + resp.status);
                        if (ct.indexOf('application/pdf') >= 0) {
                            return resp.blob().then(function(blob) {
                                reported = true;
                                window.__ecutPdfCaptureActive = false;
                                sendBlobIfPdf(blob, dyUrl);
                                return null;
                            });
                        }
                        return resp.text();
                    }).then(function(txt) {
                        if (txt === null || reported) return;
                        window.EcutAndroidBridge.onTranscriptDebugLog('JS dyList text(len=' + txt.length + '): ' + txt.replace(/\\s+/g, ' ').slice(0, 220));
                        var found = inspectResponseTextForPdfUrl(txt || '');
                        if (found) {
                            reportUrl(found, 'dyList');
                        } else if (!useSelectedId && ensureStudentRowSelected()) {
                            tryDirectDyListApi(true);
                        } else {
                            window.EcutAndroidBridge.onTranscriptDebugLog('JS dyList yielded no PDF URL -> fallback triggerButton');
                            triggerButton();
                        }
                    }).catch(function(err) {
                        window.EcutAndroidBridge.onTranscriptDebugLog('JS dyList err=' + (err ? err.message : err) + ' -> triggerButton');
                        if (!reported) triggerButton();
                    });
                }

                var initWait = 0;
                function startWhenReady() {
                    initWait++;
                    var hasBtn = !!document.querySelector('#btn_dy, #btn_a3dy');
                    var rowCount = 0;
                    try {
                        rowCount = (window.jQuery && window.jQuery('#tabGrid').length) ? (window.jQuery('#tabGrid').jqGrid('getDataIDs') || []).length : 0;
                    } catch (e) {}
                    if ((hasBtn && rowCount > 0) || initWait >= 8) {
                        window.EcutAndroidBridge.onTranscriptDebugLog('JS startWhenReady tries=' + initWait + ' hasBtn=' + hasBtn + ' rows=' + rowCount);
                        ensureStudentRowSelected();
                        tryDirectDyListApi(false);
                    } else {
                        setTimeout(startWhenReady, 250);
                    }
                }
                setTimeout(startWhenReady, 200);
            } catch (e) {
                window.__ecutPdfCaptureActive = false;
                window.EcutAndroidBridge.onTranscriptPdfFail('获取成绩单异常: ' + e.message);
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    private func handleTranscriptPdfBase64(_ dataUri: String, isA3: Bool) {
        isTranscriptCapturing = false
        let rawB64: String
        if let commaIdx = dataUri.firstIndex(of: ",") {
            rawB64 = String(dataUri[dataUri.index(after: commaIdx)...])
        } else {
            rawB64 = dataUri
        }
        guard let data = Data(base64Encoded: rawB64, options: .ignoreUnknownCharacters), data.count > 256 else {
            logPdfDebug("handleTranscriptPdfBase64 decode failed len=\(dataUri.count)")
            onTranscriptPdfError?("解码成绩单 PDF 数据失败")
            return
        }
        logPdfDebug("handleTranscriptPdfBase64 decoded \(data.count) bytes")
        saveAndNotifyPdfData(data, isA3: isA3)
    }

    private func saveAndNotifyPdfData(_ data: Data, isA3: Bool, sourceURL: URL? = nil) {
        guard data.count >= 512 else {
            let headTxt = String(data: data, encoding: .utf8) ?? ""
            logPdfDebug("saveAndNotifyPdfData TOO SMALL size=\(data.count) url=\(sourceURL?.absoluteString ?? "-") text=\(headTxt.prefix(180))")
            onTranscriptPdfError?("返回的成绩单文件为空（仅 \(data.count) 字节），请重新登录教务后再试")
            return
        }
        // Check %PDF within first 1024 bytes (tolerate leading BOM / whitespace before %PDF-)
        let scanSlice = data.prefix(1024)
        var validPdfData = data
        let hasPdfMagic: Bool = {
            if let marker = "%PDF".data(using: .ascii), let range = scanSlice.range(of: marker) {
                if range.lowerBound != data.startIndex {
                    validPdfData = data.subdata(in: range.lowerBound..<data.endIndex)
                }
                return true
            }
            return false
        }()

        guard hasPdfMagic else {
            let headHex = data.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
            let rawText = String(data: data.prefix(4096), encoding: .utf8)
                ?? String(data: data.prefix(4096), encoding: .ascii)
                ?? ""
            var titleStr = ""
            if let tRegex = try? NSRegularExpression(pattern: #"<title[^>]*>(.*?)</title>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]),
               let m = tRegex.firstMatch(in: rawText, range: NSRange(rawText.startIndex..., in: rawText)),
               let r = Range(m.range(at: 1), in: rawText) {
                titleStr = String(rawText[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let strippedBody = rawText
                .replacingOccurrences(of: #"(?is)<head\b[^>]*>.*?</head>"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<script\b[^>]*>.*?</script>"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<style\b[^>]*>.*?</style>"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let compactRaw = rawText
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let displaySnippet = !titleStr.isEmpty
                ? "标题:《\(titleStr)》 \(strippedBody.prefix(80))"
                : (!strippedBody.isEmpty ? String(strippedBody.prefix(110)) : String(compactRaw.prefix(110)))

            logPdfDebug("NON-PDF size=\(data.count) url=\(sourceURL?.absoluteString ?? "-") hex=[\(headHex)] title=\(titleStr) raw=\(String(compactRaw.prefix(320)))")
            let hint = displaySnippet.isEmpty ? "hex=\(headHex), \(data.count)B" : displaySnippet
            onTranscriptPdfError?("教务报表服务返回非 PDF 内容（\(hint)），请查看下方 Debug 日志并可点「打开教务打印原页」")
            return
        }

        let fileName = buildTranscriptFileName(formatLabel: activeTranscriptFormatLabel, isA3: isA3)
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try validPdfData.write(to: dest, options: .atomic)
            logPdfDebug("SUCCESS PDF saved \(validPdfData.count) bytes -> \(dest.lastPathComponent)")
            onTranscriptPdfReady?(dest, fileName, isA3)
        } catch {
            onTranscriptPdfError?("保存成绩单失败: \(error.localizedDescription)")
        }
    }

    private func buildTranscriptFileName(formatLabel: String, isA3: Bool) -> String {
        let rawType = formatLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "成绩单"
            : formatLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let typePart = (isA3 && !rawType.uppercased().contains("A3")) ? "\(rawType)(A3)" : rawType

        let storedName = UserDefaults.standard.string(forKey: "ecut_student_name") ?? ""
        let resolvedName = (studentDisplayName.isEmpty ? storedName : studentDisplayName)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let dateStr = df.string(from: Date())

        let parts = [typePart, resolvedName, dateStr].filter { !$0.isEmpty }
        let rawBase = parts.joined(separator: "-")
        let sanitized = rawBase.replacingOccurrences(of: #"[\\/:*?"<>|]"#, with: "_", options: .regularExpression)
        return "\(sanitized).pdf"
    }

    private func downloadPdfWithWebViewCookies(url: URL, isA3: Bool, depth: Int = 0, triedExportOp: Bool = false) {
        var targetStr = url.absoluteString
        if var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let pathLower = comps.path.lowercased()
            if pathLower.contains("viewer.html"),
               let fileParam = comps.queryItems?.first(where: { $0.name == "file" })?.value,
               let resolved = URL(string: fileParam, relativeTo: url)?.absoluteURL {
                targetStr = resolved.absoluteString
            } else if pathLower.contains("reportserver") {
                var items = comps.queryItems ?? []
                if !items.contains(where: { $0.name.lowercased() == "format" }) {
                    items.append(URLQueryItem(name: "format", value: "pdf"))
                }
                if triedExportOp, !items.contains(where: { $0.name.lowercased() == "op" }) {
                    items.append(URLQueryItem(name: "op", value: "export"))
                }
                comps.queryItems = items
                if let updated = comps.url { targetStr = updated.absoluteString }
            }
        }

        if let base = detectedJwglxtBase,
           let baseHost = URL(string: base)?.host,
           baseHost.contains("atrust") {
            if targetStr.contains("172.20.130.13"),
               let range = targetStr.range(of: "172.20.130.13") {
                targetStr = "https://\(baseHost)\(targetStr[range.upperBound...])"
            } else if targetStr.contains("172.20.130.4:8080"),
                      let range = targetStr.range(of: "172.20.130.4:8080") {
                let suffix = baseHost.split(separator: ".", maxSplits: 1).dropFirst().first.map(String.init) ?? "atrust.ecut.edu.cn"
                targetStr = "https://172-20-130-4-8080.\(suffix)\(targetStr[range.upperBound...])"
            }
        }

        guard let finalURL = URL(string: targetStr) else {
            logPdfDebug("downloadPdfWithWebViewCookies INVALID URL: \(targetStr)")
            onTranscriptPdfError?("成绩单链接格式无效")
            return
        }

        logPdfDebug("NATIVE startDownload depth=\(depth) opExport=\(triedExportOp) url=\(finalURL.absoluteString)")
        var request = URLRequest(url: finalURL)
        request.timeoutInterval = 25
        if !currentLoadedUrl.isEmpty { request.setValue(currentLoadedUrl, forHTTPHeaderField: "Referer") }

        let destURL = makeTempPdfDownloadURL(isA3: isA3)
        let ctx = TranscriptDownloadContext(isA3: isA3, depth: depth, triedExportOp: triedExportOp, sourceURL: finalURL, destURL: destURL)
        getOrCreateWebView().startDownload(using: request) { [weak self] download in
            guard let self else { return }
            self.activeDownloads[ObjectIdentifier(download)] = ctx
            download.delegate = self
        }
    }

    private func makeTempPdfDownloadURL(isA3: Bool) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ecut_dl_\(isA3 ? "A3" : "A4")_\(UUID().uuidString.prefix(8)).pdf")
    }

    private func downloadPdfViaUrlSession(url finalURL: URL, isA3: Bool, depth: Int, triedExportOp: Bool) {
        logPdfDebug("FALLBACK URLSession depth=\(depth) url=\(finalURL.absoluteString)")
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            let targetHost = (finalURL.host ?? "").lowercased()
            let matchingCookies = cookies.filter { cookie in
                let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return targetHost == domain || targetHost.hasSuffix("." + domain)
            }
            let cookieHeaders = HTTPCookie.requestHeaderFields(with: matchingCookies.isEmpty ? cookies : matchingCookies)
            var request = URLRequest(url: finalURL)
            request.timeoutInterval = 25
            for (k, v) in cookieHeaders { request.setValue(v, forHTTPHeaderField: k) }
            if let ua = self?._webView?.customUserAgent { request.setValue(ua, forHTTPHeaderField: "User-Agent") }
            if let ref = self?.currentLoadedUrl, !ref.isEmpty { request.setValue(ref, forHTTPHeaderField: "Referer") }

            URLSession.shared.dataTask(with: request) { data, response, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isTranscriptCapturing = false
                    if let error {
                        self.logPdfDebug("URLSession error=\(error.localizedDescription)")
                        self.onTranscriptPdfError?("下载成绩单失败: \(error.localizedDescription)")
                        return
                    }
                    let http = response as? HTTPURLResponse
                    let ct = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
                    self.logPdfDebug("URLSession resp status=\(http?.statusCode ?? -1) ct=\(ct) finalUrl=\(response?.url?.absoluteString ?? "-") bytes=\(data?.count ?? 0)")
                    if let http, !(200...299).contains(http.statusCode) {
                        self.onTranscriptPdfError?("成绩单下载失败 (HTTP \(http.statusCode))")
                        return
                    }
                    guard let data, !data.isEmpty else {
                        self.onTranscriptPdfError?("成绩单 PDF 数据为空")
                        return
                    }
                    self.handleFetchedPdfCandidate(data: data, finalURL: response?.url ?? finalURL, isA3: isA3, depth: depth, triedExportOp: triedExportOp)
                }
            }.resume()
        }
    }

    private func handleFetchedPdfCandidate(data: Data, finalURL: URL, isA3: Bool, depth: Int, triedExportOp: Bool) {
        let head = String(data: data.prefix(16), encoding: .ascii) ?? ""
        if head.contains("%PDF") {
            isTranscriptCapturing = false
            saveAndNotifyPdfData(data, isA3: isA3, sourceURL: finalURL)
            return
        }

        if depth < 3 {
            let html = String(data: data.prefix(65_536), encoding: .utf8) ?? ""
            let patterns = [
                #"["']((?:https?://|/|templete/|scorePrint/)[^"'\s<>]+\.pdf(?:\?[^"'\s<>]*)?)["']"#,
                #"["']((?:https?://|/)?[^"'\s<>]*ReportServer[^"'\s<>]*)["']"#,
                #"["']((?:https?://|/)?[^"'\s<>]*templete/scorePrint/[^"'\s<>]*)["']"#,
                #"["']((?:https?://|/)?[^"'\s<>]*viewer\.html\?[^"'\s<>]*)["']"#
            ]
            for pat in patterns {
                if let regex = try? NSRegularExpression(pattern: pat, options: .caseInsensitive),
                   let m = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                   let r = Range(m.range(at: 1), in: html),
                   let nextURL = URL(string: String(html[r]), relativeTo: finalURL)?.absoluteURL,
                   nextURL != finalURL {
                    downloadPdfWithWebViewCookies(url: nextURL, isA3: isA3, depth: depth + 1, triedExportOp: triedExportOp)
                    return
                }
            }

            // FineReport viewer HTML often carries a server-rendered sessionID we can directly export as PDF
            let lowerUrl = finalURL.absoluteString.lowercased()
            if lowerUrl.contains("reportserver") || html.lowercased().contains("reportserver") || html.contains("currentSessionID") {
                if let regex = try? NSRegularExpression(pattern: #"(?:currentSessionID|sessionID)\s*[:=]\s*['"]?([A-Za-z0-9_-]{4,})['"]?"#, options: .caseInsensitive),
                   let m = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                   let r = Range(m.range(at: 1), in: html),
                   var comps = URLComponents(url: finalURL, resolvingAgainstBaseURL: false) {
                    let sid = String(html[r])
                    comps.queryItems = [
                        URLQueryItem(name: "sessionID", value: sid),
                        URLQueryItem(name: "op", value: "export"),
                        URLQueryItem(name: "format", value: "pdf")
                    ]
                    if let exportURL = comps.url, exportURL != finalURL {
                        downloadPdfWithWebViewCookies(url: exportURL, isA3: isA3, depth: depth + 1, triedExportOp: true)
                        return
                    }
                }
                if lowerUrl.contains("reportserver"), !triedExportOp {
                    downloadPdfWithWebViewCookies(url: finalURL, isA3: isA3, depth: depth + 1, triedExportOp: true)
                    return
                }
            }
        }

        isTranscriptCapturing = false
        saveAndNotifyPdfData(data, isA3: isA3, sourceURL: finalURL)
    }

    // MARK: - Login Autofill

    func injectCredentialsToLoginPage(username: String, password: String, isBackgroundAuto: Bool) {
        let qUser = escapeJsQuoted(username)
        let qPass = escapeJsQuoted(password)
        let bgFlag = isBackgroundAuto ? "true" : "false"
        let js = """
        (function() {
            var IS_BG_AUTO = \(bgFlag);
            var USER_VAL = \(qUser);
            var PASS_VAL = \(qPass);
            var reported = false;

            function report(status, detail) {
                if (reported) return;
                reported = true;
                try {
                    window.EcutAndroidBridge.onLoginInjectResult(status, detail || '', IS_BG_AUTO);
                } catch (e) {}
            }

            function isReallyVisible(el) {
                if (!el) return false;
                if (el.type && el.type.toLowerCase() === 'hidden') return false;
                var cur = el;
                while (cur && cur.nodeType === 1) {
                    var st = window.getComputedStyle(cur);
                    if (!st || st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity) === 0) {
                        return false;
                    }
                    cur = cur.parentElement;
                }
                return true;
            }

            function setVal(el, val) {
                if (!el) return false;
                try {
                    var desc = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value');
                    if (desc && desc.set) desc.set.call(el, val);
                    else el.value = val;
                } catch (e) {
                    el.value = val;
                }
                if (window.jQuery) {
                    try { window.jQuery(el).val(val); } catch (e) {}
                }
                try { el.dispatchEvent(new Event('input', { bubbles: true })); } catch (e) {}
                try { el.dispatchEvent(new Event('compositionend', { bubbles: true })); } catch (e) {}
                try { el.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true, key: 'a' })); } catch (e) {}
                try { el.dispatchEvent(new Event('change', { bubbles: true })); } catch (e) {}
                try { el.dispatchEvent(new Event('blur', { bubbles: true })); } catch (e) {}
                return true;
            }

            function findVisibleServerError(root) {
                var selectors = '#msg, .auth_error, .el-message--error, .el-form-item__error, .login-error, .error-msg, #tips';
                var nodes = (root || document).querySelectorAll(selectors);
                for (var i = 0; i < nodes.length; i++) {
                    var n = nodes[i];
                    if (!isReallyVisible(n)) continue;
                    var txt = (n.textContent || '').replace(/\\s+/g, ' ').trim();
                    if (!txt) continue;
                    if (txt.indexOf('误') >= 0 || txt.indexOf('错') >= 0 || txt.indexOf('锁') >= 0 ||
                        txt.indexOf('冻') >= 0 || txt.indexOf('验证') >= 0 || txt.indexOf('失败') >= 0 ||
                        txt.indexOf('失效') >= 0 || txt.indexOf('不存在') >= 0) {
                        return txt;
                    }
                }
                return '';
            }

            function handleEcutCasForm(casForm) {
                var tab01 = (casForm.closest && casForm.closest('.auth_tab_content_item')) || document.querySelector('div[tabid="01"]');
                var accLi = document.getElementById('accountLogin');
                if (tab01 && !isReallyVisible(tab01)) {
                    try {
                        if (typeof window.selectLi === 'function' && window.jQuery && accLi) {
                            window.selectLi(window.jQuery(accLi));
                        } else if (accLi) {
                            accLi.click();
                        }
                    } catch (e) {}
                    var allTabs = document.querySelectorAll('.auth_tab_content_item');
                    for (var t = 0; t < allTabs.length; t++) {
                        allTabs[t].style.display = (allTabs[t] === tab01) ? 'block' : 'none';
                    }
                }

                if (IS_BG_AUTO) {
                    var preErr = findVisibleServerError(casForm) || findVisibleServerError(document);
                    if (preErr) {
                        report('LOGIN_ERROR', '统一认证提示：' + preErr);
                        return;
                    }
                }

                var uEl = casForm.querySelector('#username, input[name="username"]');
                var pEl = casForm.querySelector('#password, input[type="password"]');
                var okU = setVal(uEl, USER_VAL);
                var okP = setVal(pEl, PASS_VAL);

                var rem = casForm.querySelector('#rememberMe');
                if (rem && !rem.checked) {
                    try {
                        if (window.jQuery && typeof window.jQuery(rem).iCheck === 'function') {
                            window.jQuery(rem).iCheck('check');
                        } else {
                            rem.checked = true;
                            rem.dispatchEvent(new Event('change', { bubbles: true }));
                        }
                    } catch (e) {
                        rem.checked = true;
                    }
                }

                if (!okU || !okP) {
                    report('NO_FORM', '未定位到统一认证账号密码输入框');
                    return;
                }

                setTimeout(function() {
                    var capInputs = casForm.querySelectorAll('#cpatchaDiv input[type="text"], #cpatchaDiv input[name="captchaResponse"], input[name="captchaResponse"]');
                    for (var c = 0; c < capInputs.length; c++) {
                        var ci = capInputs[c];
                        if (isReallyVisible(ci) && !(ci.value || '').trim()) {
                            if (!IS_BG_AUTO) { try { ci.focus(); } catch (e) {} }
                            report('CAPTCHA', '统一身份认证需要输入图形验证码，请手动输入后登录');
                            return;
                        }
                    }

                    window.__ecutNavLeaving = false;
                    window.addEventListener('beforeunload', function() {
                        window.__ecutNavLeaving = true;
                    });

                    var formSubmitFired = false;
                    var onSubmitProbe = function(ev) {
                        if (!ev.defaultPrevented) {
                            formSubmitFired = true;
                        }
                    };
                    casForm.addEventListener('submit', onSubmitProbe);

                    var submitBtn = casForm.querySelector('button[type="submit"].auth_login_btn') ||
                        casForm.querySelector('button[type="submit"], input[type="submit"], .auth_login_btn');

                    if (submitBtn) {
                        submitBtn.click();
                    } else if (window.jQuery) {
                        window.jQuery(casForm).trigger('submit');
                    } else {
                        casForm.submit();
                    }

                    setTimeout(function() {
                        casForm.removeEventListener('submit', onSubmitProbe);
                        var encEl = casForm.querySelector('#passwordEncrypt');
                        if (window.__ecutNavLeaving || formSubmitFired || (encEl && encEl.value && encEl.value.length > 0)) {
                            report('SUBMITTED', '全自动流程进行中：已提交统一身份认证（无需点击）…');
                            return;
                        }
                        var postCap = casForm.querySelectorAll('#cpatchaDiv input[type="text"], input[name="captchaResponse"]');
                        for (var k = 0; k < postCap.length; k++) {
                            if (isReallyVisible(postCap[k]) && !(postCap[k].value || '').trim()) {
                                if (!IS_BG_AUTO) { try { postCap[k].focus(); } catch (e) {} }
                                report('CAPTCHA', '需要输入图形验证码，请手动输入后登录');
                                return;
                            }
                        }
                        var postErr = findVisibleServerError(casForm);
                        if (postErr) {
                            report('LOGIN_ERROR', '登录校验提示：' + postErr);
                            return;
                        }
                        try {
                            var saltEl = casForm.querySelector('#pwdDefaultEncryptSalt') || document.getElementById('pwdDefaultEncryptSalt');
                            var salt = (saltEl && saltEl.value) || window.pwdDefaultEncryptSalt || '';
                            if (encEl && !encEl.value) {
                                if (typeof window.encryptAES === 'function' && salt) {
                                    encEl.value = window.encryptAES(PASS_VAL, salt);
                                } else {
                                    encEl.value = PASS_VAL;
                                }
                            }
                            casForm.submit();
                        } catch (e) {}
                        report('SUBMITTED', '全自动流程进行中：已提交认证登录（无需点击）…');
                    }, 500);
                }, 340);
            }

            var switchedPasswordTab = false;

            function handleGenericOrAtrustLogin(attempt) {
                var casForm = document.getElementById('casLoginForm');
                if (casForm) {
                    handleEcutCasForm(casForm);
                    return;
                }

                var allInputs = Array.prototype.slice.call(document.querySelectorAll('input')).filter(function(el) {
                    return isReallyVisible(el) && !el.disabled && !el.readOnly;
                });
                var passEl = allInputs.find(function(el) {
                    return (el.type || '').toLowerCase() === 'password';
                });

                if (!passEl) {
                    // Check if aTrust / CAS shows a tab toggle ("账号登录" / "密码登录") or SSO entry ("统一身份认证")
                    var tabOrSso = Array.prototype.slice.call(document.querySelectorAll('a, button, input[type="button"], div[role="tab"], li, span'));
                    var switchTab = tabOrSso.find(function(el) {
                        if (!isReallyVisible(el)) return false;
                        var t = ((el.textContent || el.value || '').replace(/\\s+/g, '')).trim();
                        return t === '账号登录' || t === '密码登录' || t === '用户名登录' || t === '用户名密码登录' || t === '账密登录';
                    });
                    if (switchTab && !switchedPasswordTab) {
                        switchedPasswordTab = true;
                        try {
                            switchTab.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, view: window }));
                            switchTab.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true, view: window }));
                            switchTab.click();
                        } catch (e) {}
                        setTimeout(function() { handleGenericOrAtrustLogin(attempt + 1); }, 350);
                        return;
                    }

                    var ssoTarget = tabOrSso.find(function(el) {
                        if (!isReallyVisible(el)) return false;
                        var t = ((el.textContent || el.value || '').replace(/\\s+/g, '')).trim();
                        return t.indexOf('统一身份认证') >= 0 || t.indexOf('统一认证登录') >= 0;
                    });
                    if (ssoTarget) {
                        if (ssoTarget.tagName === 'A' && ssoTarget.href && ssoTarget.href.indexOf('http') === 0) {
                            window.location.href = ssoTarget.href;
                        } else {
                            ssoTarget.click();
                        }
                        report('SUBMITTED', '正在跳转统一身份认证登录…');
                        return;
                    }

                    if (attempt < 14) {
                        setTimeout(function() { handleGenericOrAtrustLogin(attempt + 1); }, 320);
                    } else {
                        report('NO_FORM', '未检测到登录表单，请在网页中确认');
                    }
                    return;
                }

                if (IS_BG_AUTO) {
                    var preErr = findVisibleServerError(document);
                    if (preErr) {
                        report('LOGIN_ERROR', '登录页面提示：' + preErr);
                        return;
                    }
                }

                var userEl = allInputs.find(function(el) {
                    var t = (el.type || '').toLowerCase();
                    if (t !== 'text' && t !== 'tel' && t !== 'email' && t !== '') return false;
                    var h = ((el.name || '') + ' ' + (el.id || '') + ' ' + (el.placeholder || '')).toLowerCase();
                    return h.indexOf('user') >= 0 || h.indexOf('yhm') >= 0 || h.indexOf('account') >= 0 ||
                           h.indexOf('login') >= 0 || h.indexOf('学号') >= 0 || h.indexOf('账号') >= 0 || h.indexOf('工号') >= 0;
                }) || allInputs.find(function(el) {
                    var t = (el.type || '').toLowerCase();
                    return (t === 'text' || t === 'tel' || t === 'email') && el !== passEl;
                });

                var okU = setVal(userEl, USER_VAL);
                var okP = setVal(passEl, PASS_VAL);

                // Auto-check agreement / remember-me checkboxes (including ElementUI/AntD wrappers) on Sangfor aTrust
                var checkboxes = document.querySelectorAll('input[type="checkbox"]');
                for (var cb = 0; cb < checkboxes.length; cb++) {
                    var box = checkboxes[cb];
                    if (box.checked) continue;
                    var lblWrap = box.closest ? box.closest('label, .el-checkbox, .ant-checkbox-wrapper') : null;
                    var lblTxt = ((lblWrap && lblWrap.textContent) || (box.parentElement && box.parentElement.textContent) || '').trim();
                    if (lblTxt.indexOf('同意') >= 0 || lblTxt.indexOf('协议') >= 0 || lblTxt.indexOf('记住') >= 0 || lblTxt.indexOf('免登录') >= 0 || lblTxt.indexOf('条款') >= 0) {
                        try {
                            if (lblWrap) lblWrap.click();
                            if (!box.checked) box.click();
                        } catch (e) { box.checked = true; }
                    }
                }

                if (!okU || !okP) {
                    report('NO_FORM', '未能完整填入账号密码，请手动登录');
                    return;
                }

                var capEl = allInputs.find(function(el) {
                    if (el === userEl || el === passEl) return false;
                    var h = ((el.name || '') + ' ' + (el.id || '') + ' ' + (el.placeholder || '')).toLowerCase();
                    return (h.indexOf('captcha') >= 0 || h.indexOf('verify') >= 0 || h.indexOf('yzm') >= 0 ||
                            h.indexOf('验证') >= 0 || h.indexOf('图形') >= 0) && !(el.value || '').trim();
                });
                if (capEl) {
                    if (!IS_BG_AUTO) { try { capEl.focus(); } catch (e) {} }
                    report('CAPTCHA', '检测到图形验证码，请手动输入后登录');
                    return;
                }

                setTimeout(function() {
                    var candidates = Array.prototype.slice.call(
                        document.querySelectorAll('#login_submit, #dl, button[type="submit"], input[type="submit"], .auth_login_btn, button.login-btn, div.login-btn, .el-button--primary, .ant-btn-primary, [class*="login"] button, [role="button"], button, a.btn, input[type="button"]')
                    ).filter(function(el) {
                        return isReallyVisible(el) && !el.disabled;
                    });
                    var btn = candidates.find(function(el) {
                        var tag = (el.tagName || '').toLowerCase();
                        var t = ((el.textContent || el.value || '').replace(/\\s+/g, '')).trim();
                        return t === '登录' || t === '立即登录' || t === '账号登录' || t === '确认登录' || t === 'Login' ||
                               (tag === 'button' && el.type === 'submit') || el.id === 'dl' || el.id === 'login_submit';
                    }) || candidates[0];

                    if (btn) {
                        try {
                            btn.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, view: window }));
                            btn.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true, view: window }));
                        } catch (e) {}
                        btn.click();
                        report('SUBMITTED', '全自动流程进行中：已填充并自动登录（无需点击）…');
                    } else if (passEl && passEl.form && typeof passEl.form.requestSubmit === 'function') {
                        passEl.form.requestSubmit();
                        report('SUBMITTED', '全自动流程进行中：已自动提交表单（无需点击）…');
                    } else {
                        report('FILLED', '已填充账号密码，请点击登录');
                    }
                }, 260);
            }

            try {
                handleGenericOrAtrustLogin(0);
            } catch (e) {
                report('ERROR', String(e && e.message ? e.message : e));
            }
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - Internal URL Routing

    private func handleUrlTransition(_ currentUrl: String, title: String, isPageFinished: Bool) {
        currentLoadedUrl = currentUrl
        onPageUrlChanged?(currentUrl, title)

        let lower = currentUrl.lowercased()
        let isLoginPage = lower.contains("login_slogin") ||
            lower.contains("/authserver/login") ||
            lower.contains("/cas/login") ||
            lower.contains("#/login") ||
            lower.contains("portal/#!/login") ||
            (lower.contains("atrust") && (lower.contains("/login") || lower.contains("/passport/")))

        if isPageFinished {
            injectWindowOpenPatch()
            bypassBrowserCompatibilityPage()
        }

        if isLoginPage {
            isSessionLiveVerified = false
            autoJumpedFromEhall = false
            autoJumpedFromAtrust = false
            isInspectingAtrustCenter = false
            if isTranscriptCapturing || pendingTranscriptRequest != nil {
                pendingTranscriptRequest = nil
                isTranscriptCapturing = false
                onTranscriptPdfError?("教务会话已过期，请先登录教务后再导出官方成绩单")
            }
            onPortalStageChanged?(.loginPage, currentUrl, "请完成统一身份认证登录")
            let isSpaHashLogin = lower.contains("#/login") || lower.contains("portal/#!/login") || lower.contains("/passport/")
            if isPageFinished || isSpaHashLogin {
                notifyLoginPageReadyIfNeeded(currentUrl)
            }
            return
        }

        if lower.contains("/jwglxt") && !lower.contains("login_slogin") && !lower.contains("/sso/") {
            if let base = extractJwglxtBase(currentUrl) {
                detectedJwglxtBase = base
                isSessionLiveVerified = true
                isInspectingAtrustCenter = false
                lastNotifiedLoginSignature = ""
                onPortalStageChanged?(.jwglxtReady, currentUrl, "已进入正方教务")

                if isPageFinished {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                        guard let self else { return }
                        let latestLower = self.currentLoadedUrl.lowercased()
                        guard latestLower.contains("/jwglxt"), !latestLower.contains("login_slogin") else { return }
                        self.onJwglxtReady?(base)

                        if let (yr, tm) = self.pendingScheduleRequest {
                            self.pendingScheduleRequest = nil
                            self.executeSameOriginScheduleFetch(year: yr, term: tm, base: base, allowAutoDetect: true)
                        }
                        if self.pendingGradesRequest {
                            self.pendingGradesRequest = false
                            self.executeSameOriginGradesFetch(base: base)
                        }

                        if latestLower.contains("/xspj") {
                            self.injectPingjiaoListExtractor()
                        } else if latestLower.contains("/xsxk/") {
                            self.fetchSelectableCoursesFromPage(autoClickQuery: true)
                        } else if latestLower.contains("/xsxy/xsxyqk") && self.pendingAcademicProgress {
                            self.pendingAcademicProgress = false
                            self.injectAcademicProgressScraper()
                        } else if latestLower.contains("/bysxxcx/xscjzbdy"), let (a3, fmt) = self.pendingTranscriptRequest {
                            self.pendingTranscriptRequest = nil
                            self.activeTranscriptDownloadA3 = a3
                            self.isTranscriptCapturing = true
                            self.injectTranscriptPdfTrigger(isA3: a3, formatLabel: fmt)
                        } else if latestLower.contains("/cdjy/cdjy_cxkxcdlb") {
                            if self.pendingEmptyRoomMeta {
                                self.pendingEmptyRoomMeta = false
                                self.injectEmptyRoomMetaExtractor()
                            } else if let cId = self.pendingCampusChange {
                                self.pendingCampusChange = nil
                                self.executeCampusChangeOnPage(cId)
                            } else if let q = self.pendingEmptyRoomQuery {
                                self.pendingEmptyRoomQuery = nil
                                self.executeEmptyRoomQueryOnPage(q)
                            }
                        }
                    }
                }
            }
            return
        }

        let isEhallIntermediate = lower.contains("/login?") || lower.hasSuffix("/login") || lower.contains("ticket=") || lower.contains("appshow")
        if lower.contains("ehall") && !isEhallIntermediate {
            isInspectingAtrustCenter = false
            lastNotifiedLoginSignature = ""
            if let origin = extractOrigin(currentUrl) {
                detectedEhallOrigin = origin
            }
            onPortalStageChanged?(.ehallReady, currentUrl, "已进入网上办事大厅，正在跳转正方教务…")
            if isPageFinished {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self else { return }
                    let cur = self.currentLoadedUrl.lowercased()
                    if cur.contains("ehall") && !cur.contains("/login?") && !cur.contains("ticket=") {
                        self.inspectEhallAppsAndAutoEnterJw()
                    }
                }
            }
            return
        }

        if lower.contains("atrust") && (lower.contains("app_center") || lower.contains("/portal/")) {
            if let origin = extractOrigin(currentUrl) {
                detectedAtrustOrigin = origin
            }
            onPortalStageChanged?(
                .atrustCenter,
                currentUrl,
                !autoJumpedFromAtrust ? "全自动流程进行中：已到达 aTrust，正自动打开教务（无需点击）…" : "全自动流程进行中：正在通过 aTrust 跳转正方教务…"
            )
            if (isPageFinished || lower.contains("app_center")) && !autoJumpedFromAtrust && !isInspectingAtrustCenter {
                isInspectingAtrustCenter = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    guard let self else { return }
                    let cur = self.currentLoadedUrl.lowercased()
                    guard cur.contains("atrust"),
                          (cur.contains("app_center") || cur.contains("/portal/")),
                          !cur.contains("login") else {
                        self.isInspectingAtrustCenter = false
                        return
                    }
                    self.inspectAtrustCenterAndAutoEnterJw()
                }
            }
        }
    }

    /// Watchdog helper called during background auto-login when aTrust/CAS SPA finished rendering late or stayed on App Center.
    func nudgeAtrustOrLoginIfStuck(username: String, password: String, route: NetworkRoute, isBackgroundAuto: Bool) {
        let lower = currentLoadedUrl.lowercased()
        guard !lower.contains("/jwglxt") || lower.contains("login_slogin") else { return }

        if lower.contains("atrust") && (lower.contains("app_center") || lower.contains("/portal/")) && !lower.contains("login") {
            autoJumpedFromAtrust = false
            isInspectingAtrustCenter = false
            inspectAtrustCenterAndAutoEnterJw(forceRestart: true)
            return
        }

        let checkJs = """
        (function() {
            var errs = document.querySelectorAll('#msg, .auth_error, .el-message--error, .el-form-item__error, .login-error, #tips');
            for (var i = 0; i < errs.length; i++) {
                var st = window.getComputedStyle(errs[i]);
                var txt = (errs[i].textContent || '').replace(/\\s+/g, '');
                if (st && st.display !== 'none' && st.visibility !== 'hidden' && txt &&
                    (txt.indexOf('误') >= 0 || txt.indexOf('错') >= 0 || txt.indexOf('锁') >= 0 || txt.indexOf('验证') >= 0)) {
                    return 'HAS_ERROR';
                }
            }
            var passes = document.querySelectorAll('input[type="password"]');
            for (var p = 0; p < passes.length; p++) {
                var pst = window.getComputedStyle(passes[p]);
                if (pst && pst.display !== 'none' && pst.visibility !== 'hidden' && !(passes[p].value || '').trim()) {
                    return 'NEEDS_FILL';
                }
            }
            var tabs = document.querySelectorAll('a, button, div[role="tab"], li, span');
            for (var t = 0; t < tabs.length; t++) {
                var tt = ((tabs[t].textContent || '').replace(/\\s+/g, '')).trim();
                if (tt === '账号登录' || tt === '密码登录' || tt === '用户名密码登录') {
                    return 'NEEDS_FILL';
                }
            }
            return 'NONE';
        })();
        """
        getOrCreateWebView().evaluateJavaScript(checkJs) { [weak self] res, _ in
            guard let self, let flag = res as? String else { return }
            if flag == "NEEDS_FILL" {
                self.injectCredentialsToLoginPage(username: username, password: password, isBackgroundAuto: isBackgroundAuto)
            } else if lower.contains("atrust") {
                self.enterJwglxtViaSso(route: route)
            }
        }
    }

    private func notifyLoginPageReadyIfNeeded(_ currentUrl: String) {
        let baseSig = currentUrl.components(separatedBy: "?").first?.lowercased() ?? currentUrl.lowercased()
        let now = Date()
        if baseSig == lastNotifiedLoginSignature && now.timeIntervalSince(lastNotifiedLoginAt) < 3.5 {
            return
        }
        lastNotifiedLoginSignature = baseSig
        lastNotifiedLoginAt = now
        onLoginPageReady?(currentUrl)
    }

    private func inspectAtrustCenterAndAutoEnterJw(forceRestart: Bool = false) {
        let resetFlag = forceRestart ? "true" : "false"
        let js = """
        (function() {
            var nowMs = Date.now();
            if (\(resetFlag)) {
                window.__ecutAtrustInspecting = false;
            }
            if (window.__ecutAtrustInspecting && (nowMs - (window.__ecutAtrustInspectingAt || 0) < 7000)) return;
            window.__ecutAtrustInspecting = true;
            window.__ecutAtrustInspectingAt = nowMs;
            var attempts = 0;

            function isVisible(el) {
                if (!el) return false;
                var cur = el;
                while (cur && cur.nodeType === 1) {
                    var st = window.getComputedStyle(cur);
                    if (!st || st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity) === 0) {
                        return false;
                    }
                    cur = cur.parentElement;
                }
                return true;
            }

            function clickAppNode(node) {
                try {
                    var target = (node.closest && node.closest('a, li, button, [role="button"], [class*="app-item"], [class*="card"], [class*="item"]')) || node;
                    if (target.tagName === 'A') {
                        target.removeAttribute('target');
                    }
                    var innerAnchor = target.querySelector ? target.querySelector('a[href]') : null;
                    if (innerAnchor) innerAnchor.removeAttribute('target');

                    var elToClick = innerAnchor || target;
                    elToClick.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, view: window }));
                    elToClick.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true, view: window }));
                    elToClick.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window }));
                    if (typeof elToClick.click === 'function') elToClick.click();
                    if (target !== elToClick && typeof target.click === 'function') target.click();
                    return true;
                } catch (e) {
                    return false;
                }
            }

            function findCardByKeywords(keywords) {
                var nodes = Array.prototype.slice.call(document.querySelectorAll('a, button, li, span, div, p'));
                var best = null;
                var bestLen = 9999;
                for (var i = 0; i < nodes.length; i++) {
                    var n = nodes[i];
                    if (!isVisible(n)) continue;
                    var raw = (n.textContent || '').replace(/\\s+/g, '');
                    if (!raw || raw.length > 32) continue;
                    var rect = n.getBoundingClientRect ? n.getBoundingClientRect() : null;
                    if (rect && (rect.width < 4 || rect.height < 4 || rect.width > 460 || rect.height > 320)) continue;
                    var matched = keywords.some(function(kw) { return raw.indexOf(kw) >= 0; });
                    if (matched && raw.length < bestLen) {
                        best = n;
                        bestLen = raw.length;
                    }
                }
                return best;
            }

            function pollAtrust() {
                if (document.readyState === 'loading') {
                    setTimeout(pollAtrust, 250);
                    return;
                }
                attempts++;
                window.__ecutAtrustInspectingAt = Date.now();
                var hrefLower = (window.location.href || '').toLowerCase();
                if (hrefLower.indexOf('atrust') < 0 || hrefLower.indexOf('login') >= 0) {
                    window.__ecutAtrustInspecting = false;
                    return;
                }

                // 1. If aTrust SPA rendered an inline password form before hash changed, treat as login page
                var passInputs = document.querySelectorAll('input[type="password"]');
                for (var p = 0; p < passInputs.length; p++) {
                    if (isVisible(passInputs[p]) && !passInputs[p].disabled) {
                        window.__ecutAtrustInspecting = false;
                        window.EcutAndroidBridge.onAtrustAction('NEEDS_LOGIN', window.location.href);
                        return;
                    }
                }

                // 2. Auto-dismiss any aTrust confirmation dialog (e.g. kick-other-device / continue login)
                var modalBtn = findCardByKeywords(['强制登录', '继续登录', '确定', '确认', '我知道了']);
                if (modalBtn && modalBtn.closest && modalBtn.closest('.el-dialog, .el-message-box, .ant-modal, [role="dialog"]')) {
                    try {
                        var realModalBtn = (modalBtn.closest && modalBtn.closest('button, a, [role="button"]')) || modalBtn;
                        realModalBtn.click();
                    } catch (e) {}
                }

                // 3. Locate and click「教务管理系统」card inside aTrust App Center
                var jwNode = findCardByKeywords(['教务管理系统', '正方教务系统', '正方教务', '本科教务', '教务系统', '教务处']);
                if (jwNode) {
                    window.__ecutAtrustInspecting = false;
                    clickAppNode(jwNode);
                    window.EcutAndroidBridge.onAtrustAction('CLICKED_JW', (jwNode.textContent || '').trim());
                    setTimeout(function() {
                        var nowHref = (window.location.href || '').toLowerCase();
                        if (nowHref.indexOf('atrust') >= 0 && (nowHref.indexOf('app_center') >= 0 || nowHref.indexOf('/portal/') >= 0) && nowHref.indexOf('login') < 0) {
                            var ehallNode = findCardByKeywords(['网上办事大厅', '办事大厅']);
                            if (ehallNode) {
                                clickAppNode(ehallNode);
                                setTimeout(function() {
                                    var h2 = (window.location.href || '').toLowerCase();
                                    if (h2.indexOf('atrust') >= 0 && (h2.indexOf('app_center') >= 0 || h2.indexOf('/portal/') >= 0) && h2.indexOf('login') < 0) {
                                        window.EcutAndroidBridge.onAtrustAction('FALLBACK_EHALL', '');
                                    }
                                }, 1500);
                            } else {
                                window.EcutAndroidBridge.onAtrustAction('FALLBACK_EHALL', '');
                            }
                        }
                    }, 2200);
                    return;
                }

                // 3. After ~2.8s if no direct 教务管理系统 card, try 网上办事大厅 or ehall/appShow fallback
                if (attempts >= 8) {
                    var ehallCard = findCardByKeywords(['网上办事大厅', '办事大厅']);
                    if (ehallCard) {
                        window.__ecutAtrustInspecting = false;
                        clickAppNode(ehallCard);
                        window.EcutAndroidBridge.onAtrustAction('CLICKED_EHALL', (ehallCard.textContent || '').trim());
                        setTimeout(function() {
                            var h3 = (window.location.href || '').toLowerCase();
                            if (h3.indexOf('atrust') >= 0 && (h3.indexOf('app_center') >= 0 || h3.indexOf('/portal/') >= 0) && h3.indexOf('login') < 0) {
                                window.EcutAndroidBridge.onAtrustAction('FALLBACK_EHALL', '');
                            }
                        }, 1800);
                        return;
                    }
                    if (attempts >= 16) {
                        window.__ecutAtrustInspecting = false;
                        window.EcutAndroidBridge.onAtrustAction('FALLBACK_EHALL', '');
                        return;
                    }
                }

                setTimeout(pollAtrust, 350);
            }

            pollAtrust();
        })();
        """
        _webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func bypassBrowserCompatibilityPage() {
        let js = """
        (function() {
            var attempts = 0;
            function clickCompatTarget(el) {
                try {
                    if (el.tagName === 'A' && el.href && el.href.indexOf('http') === 0 && el.href.indexOf('javascript:') !== 0) {
                        window.location.href = el.href;
                        return true;
                    }
                    el.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window }));
                    if (typeof el.click === 'function') el.click();
                    return true;
                } catch (e) {
                    return false;
                }
            }
            function tryBypass() {
                attempts++;
                try {
                    var txt = (document.body && document.body.innerText) ? document.body.innerText : '';
                    if (txt.indexOf('不兼容当前版本浏览器') >= 0 || txt.indexOf('仍要访问') >= 0) {
                        var anchors = document.querySelectorAll('a, button, input[type="button"]');
                        for (var a = 0; a < anchors.length; a++) {
                            var t = (anchors[a].textContent || anchors[a].value || '').replace(/\\s+/g, '');
                            if (t.indexOf('仍要访问') >= 0) {
                                if (clickCompatTarget(anchors[a])) return;
                            }
                        }
                        var spans = document.querySelectorAll('span, div');
                        for (var s = 0; s < spans.length; s++) {
                            var st = (spans[s].textContent || '').replace(/\\s+/g, '');
                            if (st === '仍要访问') {
                                if (clickCompatTarget(spans[s])) return;
                            }
                        }
                    }
                } catch (e) {}
                if (attempts < 14) setTimeout(tryBypass, 280);
            }
            tryBypass();
        })();
        """
        _webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func injectWindowOpenPatch() {
        let js = """
        (function() {
            try {
                if (window.__ecutOpenPatched) return;
                window.__ecutOpenPatched = true;
                var origOpen = window.open;
                window.open = function(u) {
                    if (u && typeof u === 'string' && u.indexOf('javascript:') !== 0) {
                        window.location.href = u;
                        return window;
                    }
                    return origOpen ? origOpen.apply(window, arguments) : window;
                };
                document.addEventListener('click', function(e) {
                    var a = e.target && e.target.closest ? e.target.closest('a[target="_blank"]') : null;
                    if (a && a.href && a.href.indexOf('http') === 0) a.removeAttribute('target');
                }, true);
            } catch (err) {}
        })();
        """
        _webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func inspectEhallAppsAndAutoEnterJw() {
        let shouldAutoJump = !autoJumpedFromEhall
        let js = """
        (function() {
            try {
                // 若遇到 ehall 浏览器兼容性拦截页，自动点击“仍要访问”并等待跳转，绝不提前触发 appShow
                var bodyTxt = (document.body && document.body.innerText) ? document.body.innerText : '';
                if (bodyTxt.indexOf('不兼容当前版本浏览器') >= 0 || bodyTxt.indexOf('仍要访问') >= 0) {
                    var els = document.querySelectorAll('a, button, input[type="button"], span');
                    for (var k = 0; k < els.length; k++) {
                        if ((els[k].textContent || els[k].value || '').replace(/\\s+/g, '').indexOf('仍要访问') >= 0) {
                            if (els[k].tagName === 'A' && els[k].href && els[k].href.indexOf('http') === 0) {
                                window.location.href = els[k].href;
                            } else {
                                els[k].click();
                            }
                            return;
                        }
                    }
                    return;
                }
                var raw = sessionStorage.getItem('allCanUseApps') || '';
                var jwId = '\(Self.appIdJwglxt)';
                var kbId = '\(Self.appIdSchedule)';
                var cjId = '\(Self.appIdGrades)';
                var xkId = '\(Self.appIdGrabber)';
                if (raw) {
                    var apps = JSON.parse(raw);
                    if (Array.isArray(apps)) {
                        for (var i = 0; i < apps.length; i++) {
                            var a = apps[i] || {};
                            var nm = String(a.appName || a.name || '');
                            var id = String(a.appId || a.wid || '');
                            if (!id) continue;
                            if (nm.indexOf('教务管理系统') >= 0 || nm === '教务系统') jwId = id;
                            else if (nm.indexOf('课表') >= 0 && nm.indexOf('学生') >= 0) kbId = id;
                            else if (nm.indexOf('成绩') >= 0 && nm.indexOf('学生') >= 0) cjId = id;
                            else if (nm.indexOf('选课') >= 0) xkId = id;
                        }
                    }
                }
                window.EcutAndroidBridge.onEhallAppsDiscovered(jwId, kbId, cjId, xkId, \(shouldAutoJump));
            } catch (e) {
                window.EcutAndroidBridge.onEhallAppsDiscovered('\(Self.appIdJwglxt)', '\(Self.appIdSchedule)', '\(Self.appIdGrades)', '\(Self.appIdGrabber)', \(shouldAutoJump));
            }
        })();
        """
        _webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func executeSameOriginScheduleFetch(year: Int, term: Int, base: String, allowAutoDetect: Bool) {
        let xqm = term == 1 ? "3" : "12"
        let apiUrl = "\(base)/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N253508"
        let indexUrl = "\(base)/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N253508&layout=default"
        let js = """
        (function() {
            function postKb(yr, xqmVal) {
                return fetch('\(apiUrl)', {
                    method: 'POST', credentials: 'include',
                    headers: {
                        'accept': 'application/json, text/javascript, */*; q=0.01',
                        'content-type': 'application/x-www-form-urlencoded;charset=UTF-8',
                        'x-requested-with': 'XMLHttpRequest'
                    },
                    body: 'xnm=' + yr + '&xqm=' + xqmVal + '&kzlx=ck&xsdm='
                }).then(function(res) {
                    if (res.status === 901 || res.status === 401 || res.status === 403) throw new Error('登录状态已失效');
                    return res.text();
                });
            }
            postKb(\(year), '\(xqm)').then(function(txt) {
                var trimmed = (txt || '').trim();
                if (!trimmed || trimmed.charAt(0) !== '{') {
                    window.EcutAndroidBridge.onScheduleFetchError('教务会话未就绪或已过期，请重新登录');
                    return;
                }
                var obj = null;
                try { obj = JSON.parse(trimmed); } catch (e) {}
                var hasKb = obj && Array.isArray(obj.kbList) && obj.kbList.length > 0;
                if (hasKb || !\(allowAutoDetect)) {
                    window.EcutAndroidBridge.onScheduleJson(trimmed, \(year), \(term));
                    return;
                }
                fetch('\(indexUrl)', { credentials: 'include' }).then(function(r) { return r.text(); }).then(function(html) {
                    var doc = new DOMParser().parseFromString(html, 'text/html');
                    var xnmSel = doc.querySelector('#xnm');
                    var xqmSel = doc.querySelector('#xqm');
                    var realY = xnmSel ? parseInt(xnmSel.value, 10) : NaN;
                    var realXqm = xqmSel ? String(xqmSel.value || '') : '';
                    var realTerm = realXqm === '12' ? 2 : 1;
                    if (!isNaN(realY) && (realXqm === '3' || realXqm === '12') && (realY !== \(year) || realXqm !== '\(xqm)')) {
                        return postKb(realY, realXqm).then(function(txt2) {
                            var t2 = (txt2 || '').trim();
                            window.EcutAndroidBridge.onScheduleJson((t2 && t2.charAt(0) === '{') ? t2 : trimmed, realY, realTerm);
                        });
                    }
                    window.EcutAndroidBridge.onScheduleJson(trimmed, \(year), \(term));
                }).catch(function() {
                    window.EcutAndroidBridge.onScheduleJson(trimmed, \(year), \(term));
                });
            }).catch(function(err) {
                window.EcutAndroidBridge.onScheduleFetchError('拉取课表失败: ' + (err && err.message ? err.message : '网络异常'));
            });
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    private func executeSameOriginGradesFetch(base: String) {
        let url1 = "\(base)/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005"
        let url2 = "\(base)/cjcx/cjcx_cxDgXscj.html?doType=query&gnmkdm=N305005"
        let js = """
        (function() {
            var bodyStr = 'xnm=&xqm=&_search=false&nd=' + Date.now() + '&queryModel.showCount=5000&queryModel.currentPage=1&queryModel.sortName=&queryModel.sortOrder=asc&time=0';
            function postGrade(u) {
                return fetch(u, {
                    method: 'POST', credentials: 'include',
                    headers: {
                        'accept': 'application/json, text/javascript, */*; q=0.01',
                        'content-type': 'application/x-www-form-urlencoded;charset=UTF-8',
                        'x-requested-with': 'XMLHttpRequest'
                    },
                    body: bodyStr
                }).then(function(res) { return res.ok ? res.text() : null; }).then(function(txt) {
                    var t = (txt || '').trim();
                    if (!t || t.charAt(0) !== '{') return null;
                    try {
                        var obj = JSON.parse(t);
                        var arr = obj.items || obj.rows || obj.datas || [];
                        if (Array.isArray(arr) && arr.length > 0) return t;
                    } catch (e) {}
                    return null;
                }).catch(function() { return null; });
            }
            postGrade('\(url1)').then(function(r1) {
                if (r1) { window.EcutAndroidBridge.onGradesJson(r1); return; }
                return postGrade('\(url2)').then(function(r2) {
                    if (r2) window.EcutAndroidBridge.onGradesJson(r2);
                    else window.EcutAndroidBridge.onGradesNeedDomFallback('接口无数据');
                });
            });
        })();
        """
        getOrCreateWebView().evaluateJavaScript(js, completionHandler: nil)
    }

    private func extractOrigin(_ urlString: String) -> String? {
        guard let url = URL(string: urlString), let scheme = url.scheme, let host = url.host else { return nil }
        let portStr = url.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(portStr)"
    }

    private func extractJwglxtBase(_ urlString: String) -> String? {
        guard let url = URL(string: urlString), let scheme = url.scheme, let host = url.host else { return nil }
        let portStr = url.port.map { ":\($0)" } ?? ""
        let path = url.path
        guard let range = path.range(of: "/jwglxt", options: .caseInsensitive) else { return nil }
        return "\(scheme)://\(host)\(portStr)\(String(path[..<range.upperBound]))"
    }

    private func escapeJsQuoted(_ input: String) -> String {
        if let data = try? JSONEncoder().encode(input), let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "\"\""
    }
}

// MARK: - WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler & WKDownloadDelegate

extension JwglxtWebEngine: WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let isPost = navigationAction.request.httpMethod?.uppercased() == "POST"
        if !isPost, let url = navigationAction.request.url {
            let lower = url.absoluteString.lowercased()
            let isDirectPdf = lower.contains(".pdf")
                || lower.contains("templete/scoreprint")
                || lower.contains("format=pdf")
            if isDirectPdf && (isTranscriptCapturing || pendingTranscriptRequest != nil || lower.contains("templete/scoreprint")) {
                let isA3 = pendingTranscriptRequest?.0 ?? activeTranscriptDownloadA3
                pendingTranscriptRequest = nil
                isTranscriptCapturing = false
                logPdfDebug("navAction INTERCEPT url=\(url.absoluteString)")
                downloadPdfWithWebViewCookies(url: url, isA3: isA3)
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let mime = (navigationResponse.response.mimeType ?? "").lowercased()
        let urlStr = (navigationResponse.response.url?.absoluteString ?? "").lowercased()
        let suggested = (navigationResponse.response.suggestedFilename ?? "").lowercased()
        if isTranscriptCapturing || pendingTranscriptRequest != nil {
            logPdfDebug("navResponse mime=\(mime) canShow=\(navigationResponse.canShowMIMEType) file=\(suggested) url=\(urlStr.prefix(120))")
        }
        let isPdfResp = mime.contains("pdf")
            || suggested.hasSuffix(".pdf")
            || (!navigationResponse.canShowMIMEType && (isTranscriptCapturing || urlStr.contains("xscjzbdy") || urlStr.contains("scoreprint") || urlStr.contains("reportserver") || urlStr.contains("webreport")))
        if isPdfResp, let url = navigationResponse.response.url {
            let isA3 = pendingTranscriptRequest?.0 ?? activeTranscriptDownloadA3
            pendingTranscriptRequest = nil
            isTranscriptCapturing = false
            logPdfDebug("navResponse -> .download url=\(url.absoluteString)")
            pendingNavigationDownload = TranscriptDownloadContext(
                isA3: isA3,
                depth: 0,
                triedExportOp: false,
                sourceURL: url,
                destURL: makeTempPdfDownloadURL(isA3: isA3)
            )
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        if let ctx = pendingNavigationDownload {
            pendingNavigationDownload = nil
            activeDownloads[ObjectIdentifier(download)] = ctx
        } else if let url = navigationResponse.response.url {
            activeDownloads[ObjectIdentifier(download)] = TranscriptDownloadContext(
                isA3: activeTranscriptDownloadA3,
                depth: 0,
                triedExportOp: false,
                sourceURL: url,
                destURL: makeTempPdfDownloadURL(isA3: activeTranscriptDownloadA3)
            )
        }
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        if let url = navigationAction.request.url {
            activeDownloads[ObjectIdentifier(download)] = TranscriptDownloadContext(
                isA3: activeTranscriptDownloadA3,
                depth: 0,
                triedExportOp: false,
                sourceURL: url,
                destURL: makeTempPdfDownloadURL(isA3: activeTranscriptDownloadA3)
            )
        }
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let key = ObjectIdentifier(download)
        let dest = activeDownloads[key]?.destURL ?? makeTempPdfDownloadURL(isA3: activeTranscriptDownloadA3)
        try? FileManager.default.removeItem(at: dest)
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard let ctx = activeDownloads.removeValue(forKey: key) else { return }
        defer { try? FileManager.default.removeItem(at: ctx.destURL) }
        guard let data = try? Data(contentsOf: ctx.destURL), !data.isEmpty else {
            isTranscriptCapturing = false
            logPdfDebug("WKDownload finish EMPTY bytes url=\(ctx.sourceURL.absoluteString)")
            onTranscriptPdfError?("成绩单 PDF 数据为空")
            return
        }
        logPdfDebug("WKDownload finish \(data.count) bytes url=\(ctx.sourceURL.absoluteString)")
        handleFetchedPdfCandidate(data: data, finalURL: ctx.sourceURL, isA3: ctx.isA3, depth: ctx.depth, triedExportOp: ctx.triedExportOp)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let key = ObjectIdentifier(download)
        guard let ctx = activeDownloads.removeValue(forKey: key) else {
            isTranscriptCapturing = false
            logPdfDebug("WKDownload fail (no ctx): \(error.localizedDescription)")
            onTranscriptPdfError?("下载成绩单失败: \(error.localizedDescription)")
            return
        }
        logPdfDebug("WKDownload fail: \(error.localizedDescription) -> fallback URLSession")
        try? FileManager.default.removeItem(at: ctx.destURL)
        downloadPdfViaUrlSession(url: ctx.sourceURL, isA3: ctx.isA3, depth: ctx.depth, triedExportOp: ctx.triedExportOp)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let url = webView.url?.absoluteString {
            handleUrlTransition(url, title: webView.title ?? "", isPageFinished: false)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url?.absoluteString {
            handleUrlTransition(url, title: webView.title ?? "", isPageFinished: true)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        onNavigationFailed?(error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        onNavigationFailed?(error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onNavigationFailed?("网页内核进程异常中断")
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            let lower = url.absoluteString.lowercased()
            let isPost = navigationAction.request.httpMethod?.uppercased() == "POST"
            if !isPost && (lower.contains(".pdf") || lower.contains("templete/scoreprint") || lower.contains("format=pdf")) {
                let isA3 = pendingTranscriptRequest?.0 ?? activeTranscriptDownloadA3
                pendingTranscriptRequest = nil
                isTranscriptCapturing = false
                downloadPdfWithWebViewCookies(url: url, isA3: isA3)
            } else {
                // Preserve POST bodies and let navigationResponse intercept any resulting PDF download stream.
                webView.load(navigationAction.request)
            }
        }
        return nil
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "ecutBridge",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        let args = body["args"] as? [Any] ?? []

        switch action {
        case "onEhallAppsDiscovered":
            let jwId = args.indices.contains(0) ? (args[0] as? String ?? "") : ""
            let kbId = args.indices.contains(1) ? (args[1] as? String ?? "") : ""
            let cjId = args.indices.contains(2) ? (args[2] as? String ?? "") : ""
            let xkId = args.indices.contains(3) ? (args[3] as? String ?? "") : ""
            let shouldAutoJump = args.indices.contains(4) ? (args[4] as? Bool ?? false) : false

            if !jwId.isEmpty { dynamicJwAppId = jwId }
            if !kbId.isEmpty { dynamicScheduleAppId = kbId }
            if !cjId.isEmpty { dynamicGradesAppId = cjId }
            if !xkId.isEmpty { dynamicGrabberAppId = xkId }

            if shouldAutoJump && !autoJumpedFromEhall, let origin = detectedEhallOrigin, !origin.isEmpty {
                autoJumpedFromEhall = true
                let target = "\(origin)/appShow?appId=\(dynamicJwAppId)"
                onPortalStageChanged?(.ehallReady, target, "正在单点跳转进入正方教务系统…")
                loadUrl(target)
            }

        case "onScheduleJson":
            onScheduleFetched?(
                args.indices.contains(0) ? (args[0] as? String ?? "{}") : "{}",
                args.indices.contains(1) ? (args[1] as? Int ?? 2026) : 2026,
                args.indices.contains(2) ? (args[2] as? Int ?? 1) : 1
            )

        case "onScheduleFetchError":
            onScheduleError?(args.first as? String ?? "拉取课表失败")

        case "onGradesJson":
            onGradesFetched?(args.first as? String ?? "{}")

        case "onGradesNeedDomFallback":
            onGradesError?(args.first as? String ?? "接口无数据")

        case "onLoginInjectResult":
            onLoginInjectResult?(
                args.indices.contains(0) ? (args[0] as? String ?? "") : "",
                args.indices.contains(1) ? (args[1] as? String ?? "") : "",
                args.indices.contains(2) ? (args[2] as? Bool ?? false) : false
            )

        case "onSelectableCoursesJson":
            onSelectableCoursesFetched?(args.first as? String ?? "{}")

        case "onDirectSelectResult":
            onDirectSelectFeedback?(
                args.indices.contains(0) ? (args[0] as? String ?? "") : "",
                args.indices.contains(1) ? (args[1] as? Bool ?? false) : false
            )

        case "onGrabEvent":
            let msg = args.indices.contains(0) ? (args[0] as? String ?? "") : ""
            let lvlStr = (args.indices.contains(1) ? (args[1] as? String ?? "INFO") : "INFO").lowercased()
            let lvl = LogLevel(rawValue: lvlStr) ?? .info
            let code = args.indices.contains(2) ? (args[2] as? String) : nil
            onGrabberEvent?(msg, lvl, code)

        case "onGrabSuccess":
            let code = args.indices.contains(0) ? (args[0] as? String ?? "") : ""
            let detail = args.indices.contains(1) ? (args[1] as? String ?? "") : ""
            onGrabSuccess?(code, detail)

        case "onPingjiaoListJson":
            onPingjiaoListFetched?(args.first as? String ?? "[]")

        case "onPingjiaoResult":
            let msg = args.indices.contains(0) ? (args[0] as? String ?? "") : ""
            let count = args.indices.contains(1) ? (args[1] as? Int ?? 0) : 0
            onPingjiaoFeedback?(msg, count)

        case "onAcademicProgressJson":
            onAcademicProgressFetched?(args.first as? String ?? "{}")

        case "onAcademicProgressFail":
            onAcademicProgressError?(args.first as? String ?? "获取学业进展失败")

        case "onEmptyRoomMetaJson":
            onEmptyRoomMetaFetched?(args.first as? String ?? "{}")

        case "onEmptyRoomBuildingsJson":
            onEmptyRoomBuildingsUpdated?(args.first as? String ?? "[]")

        case "onEmptyClassroomsJson":
            onEmptyClassroomsFetched?(args.first as? String ?? "{}")

        case "onEmptyClassroomsFail":
            onEmptyClassroomsError?(args.first as? String ?? "查询空教室失败")

        case "onTranscriptPdfUrl":
            let urlStr = args.indices.contains(0) ? (args[0] as? String ?? "") : ""
            let isA3 = args.indices.contains(1) ? (args[1] as? Bool ?? false) : false
            logPdfDebug("Bridge onTranscriptPdfUrl: \(urlStr)")
            if let url = URL(string: urlStr) {
                downloadPdfWithWebViewCookies(url: url, isA3: isA3)
            } else {
                isTranscriptCapturing = false
                onTranscriptPdfError?("成绩单 PDF 链接解析失败: \(urlStr)")
            }

        case "onTranscriptPdfBase64":
            let b64 = args.indices.contains(0) ? (args[0] as? String ?? "") : ""
            let isA3 = args.indices.contains(1) ? (args[1] as? Bool ?? false) : false
            logPdfDebug("Bridge onTranscriptPdfBase64 len=\(b64.count)")
            handleTranscriptPdfBase64(b64, isA3: isA3)

        case "onTranscriptPdfFail", "onTranscriptPdfError":
            let reason = args.first as? String ?? "下载成绩单失败"
            logPdfDebug("Bridge \(action): \(reason)")
            isTranscriptCapturing = false
            onTranscriptPdfError?(reason)

        case "onTranscriptDebugLog":
            if let msg = args.first as? String, !msg.isEmpty {
                logPdfDebug(msg)
            }

        case "onSpaUrlChanged":
            let newUrl = args.indices.contains(0) ? (args[0] as? String ?? "") : ""
            let newTitle = args.indices.contains(1) ? (args[1] as? String ?? "") : ""
            if !newUrl.isEmpty && newUrl != currentLoadedUrl {
                handleUrlTransition(newUrl, title: newTitle, isPageFinished: false)
            }

        case "onAtrustAction":
            let act = args.indices.contains(0) ? (args[0] as? String ?? "") : ""
            let detail = args.indices.contains(1) ? (args[1] as? String ?? "") : ""
            isInspectingAtrustCenter = false
            switch act {
            case "NEEDS_LOGIN":
                isSessionLiveVerified = false
                autoJumpedFromAtrust = false
                autoJumpedFromEhall = false
                onPortalStageChanged?(.loginPage, detail.isEmpty ? currentLoadedUrl : detail, "请完成统一身份认证登录")
                notifyLoginPageReadyIfNeeded(detail.isEmpty ? currentLoadedUrl : detail)
            case "CLICKED_JW":
                autoJumpedFromAtrust = true
                onPortalStageChanged?(.atrustCenter, currentLoadedUrl, "已登录 aTrust，正在自动进入「\(detail.isEmpty ? "教务管理系统" : detail)」…")
            case "CLICKED_EHALL":
                autoJumpedFromAtrust = true
                onPortalStageChanged?(.atrustCenter, currentLoadedUrl, "已登录 aTrust，正在进入网上办事大厅…")
            case "FALLBACK_EHALL":
                autoJumpedFromAtrust = true
                let cur = currentLoadedUrl.lowercased()
                if cur.contains("atrust") && (cur.contains("app_center") || cur.contains("/portal/")) && !cur.contains("login") {
                    let targetUrl = "\(NetworkRoute.atrustWebVpn.ehallOrigin)/appShow?appId=\(dynamicJwAppId)"
                    onPortalStageChanged?(.atrustCenter, targetUrl, "已登录 aTrust，正在自动进入统一教务通道…")
                    loadUrl(targetUrl)
                }
            default:
                break
            }

        default:
            break
        }
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: WKScriptMessageHandler?
    init(delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
