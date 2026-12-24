#if UI_ACCEPTANCE
  import SwiftUI
  import QuartzCore

  // Disabled on normal launches. Isolated runs cannot use Google login.
  let measuringLibrary = CommandLine.arguments.contains("--test-dir")
    && ProcessInfo.processInfo.environment["WHALE_LOOPS"].flatMap(Int.init) != nil
    && FileManager.default.fileExists(atPath:baseDir.appendingPathComponent("acceptance.fixture").path)
  struct UIMarker: NSViewRepresentable {
    let value: String
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
      view.identifier = NSUserInterfaceItemIdentifier(value)
      Acceptance.shared.probes.setObject(view, forKey: value as NSString)
      Acceptance.shared.marker = value
      Acceptance.shared.probe = view
    }
  }

  func metrics() -> [String: Double] {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
    let code = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    precondition(code == KERN_SUCCESS)
    return [
      "footprint_MB": Double(info.phys_footprint) / 1e6, "rss_MB": Double(info.resident_size) / 1e6,
      "peak_rss_MB": Double(info.resident_size_peak) / 1e6,
    ]
  }

  @MainActor final class Acceptance: NSObject {
    static let shared = Acceptance()
    let probes = NSMapTable<NSString, NSView>.strongToWeakObjects()
    var marker = ""
    weak var probe: NSView?
    var saveDraft: (() -> Void)?
    var commitStart = 0.0
    var commitLabel = ""
    func committed() { measure(commitLabel, (now - commitStart) * 1000) }
    var results = [String: [Double]]()
    var window: NSWindow!
    weak var scroll: NSScrollView?
    var frames = [Double]()
    var offsets = [Double]()
    var started = false
    var now: Double { CACurrentMediaTime() }
    var args: [String: String] { ProcessInfo.processInfo.environment }
    var loops: Int { Int(args["WHALE_LOOPS"]!)! }
    func check(_ value: Bool, _ text: String) {
      if !value {
        FileHandle.standardError.write(Data(("验收失败 " + text + " " + marker + "\n").utf8))
        exit(3)
      }
    }
    func measure(_ name: String, _ value: Double) {
      if name.hasSuffix("_ms") && name != "frame_ms" {
        print(name, value)
        fflush(stdout)
      }
      results[name, default: []].append(value)
    }
    func sample(_ phase: String) {
      for (name, value) in metrics() { measure(phase + "_" + name, value) }
    }
    func wait(_ ready: () -> Bool) async {
      let timeout = now + 8
      while !ready() {
        check(now < timeout, "等待更新超时")
        try? await Task.sleep(for: .milliseconds(1))
      }
    }
    func presented(_ expected: String) async {
      await wait {
        guard let live = self.probes.object(forKey: expected as NSString),
          live.identifier?.rawValue == expected, live.window?.isVisible == true
        else { return false }
        self.probe = live
        return true
      }
      window = probe!.window!
      window.contentView!.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      CATransaction.flush()
      check(probe!.bounds.width > 0 && probe!.bounds.height > 0, "布局")
    }
    func time(_ name: String, _ expected: String, _ action: () -> Void) async {
      let t = now
      action()
      await presented(expected)
      measure(name, (now - t) * 1000)
      sample("active")
    }
    func allViews(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(allViews) }
    @objc func frame(_ link: CADisplayLink) {
      guard let s = scroll else { return }
      let before = s.contentView.bounds.origin.y
      s.contentView.scroll(to: NSPoint(x: 0, y: before + 28))
      s.reflectScrolledClipView(s.contentView)
      let after = s.contentView.bounds.origin.y
      if after != before {
        frames.append(now)
        offsets.append(after)
      }
    }
    func scrolling() async {
      let list = allViews(window.contentView!).compactMap { $0 as? NSScrollView }
      scroll = list.max {
        ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0)
      }
      if scroll == nil {
        print("Unable to find scroll view")
        return
      }
      let link = window.displayLink(target: self, selector: #selector(frame(_:)))
      link.add(to: .main, forMode: .common)
      let finish = now + 5
      while now < finish {
        try? await Task.sleep(for: .milliseconds(100))
        sample("active")
      }
      link.invalidate()
      guard frames.count > 2 else {
        print("No scroll frames")
        return
      }
      measure("scroll_FPS", Double(frames.count - 1) / (frames.last! - frames.first!))
      measure("scroll_distance", offsets.last! - offsets.first!)
      measure("display_Hz", Double(window.screen?.maximumFramesPerSecond ?? 0))
      for (a, b) in zip(frames, frames.dropFirst()) { measure("frame_ms", (b - a) * 1000) }
    }
    func finish() throws {
      let data = try JSONSerialization.data(
        withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
      try data.write(to: baseDir.appendingPathComponent("result.json"), options: .atomic)
      exit(0)
    }
    func preview(_ name:String) async {
      try? await Task.sleep(for:.milliseconds(350))
      let view=window.contentView!
      let image=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
      view.cacheDisplay(in:view.bounds,to:image)
      let png=image.representation(using:.png,properties:[:])!
      try! png.write(to:baseDir.deletingLastPathComponent().appendingPathComponent("sample-"+name+".png"))
    }
    func run(_ model: Model) async {
      if started { return }
      started = true
      check(
        CommandLine.arguments.contains("--test-dir")
          && FileManager.default.fileExists(
            atPath: baseDir.appendingPathComponent("acceptance.fixture").path),
        "只接受隔离库")
      let all = "list/library/10000/fixture-00000"
      await presented(all)
      measure("cold_ms", (Date().timeIntervalSince1970 - Double(args["WHALE_LAUNCH"]!)!) * 1000)
      check(model.amount == 15000 && !model.snapshot.service.ready, "合成库初始化")
      sample("launch")
      if args["WHALE_PREVIEW"]=="1" {
        func height(_ n:Int)->CGFloat{
          NSHostingView(rootView:ExpandedAnswer(text:String(repeating:"白鲸",count:n)).frame(width:360)).fittingSize.height
        }
        let sizes=[height(4),height(32),height(600)]
        print("Answer heights",sizes)
        check(sizes[0]>0 && sizes[0]<sizes[1] && sizes[1]<sizes[2] && sizes[2]<=160,"答案随行数变高且不超限")
        let item=model.snapshot.all[0]
        UserDefaults.standard.set(true,forKey:"grid")
        func checkReturn(_ name:String) async {
          try? await Task.sleep(for:.milliseconds(450))
          let views=allViews(window.contentView!).compactMap{$0 as? NSScrollView}
          let original=views.max{($0.documentView?.frame.height ?? 0)<($1.documentView?.frame.height ?? 0)}!
          original.contentView.scroll(to:NSPoint(x:0,y:1273))
          original.reflectScrolledClipView(original.contentView)
          try? await Task.sleep(for:.milliseconds(350))
          let start=original.contentView.bounds.origin.y
          check(start>1000,"预滚动")
          model.detail=item.id
          await presented("book/"+item.title)
          model.detail=nil
          await presented(all)
          try? await Task.sleep(for:.milliseconds(350))
          let grid=allViews(window.contentView!).compactMap{$0 as? NSScrollView}.max{($0.documentView?.frame.height ?? 0)<($1.documentView?.frame.height ?? 0)}!
          check(grid.window != nil && abs(grid.contentView.bounds.origin.y-start)<1,"返回位置 "+name+" "+String(describing:grid.contentView.bounds.origin.y))
          print("Return position",name,start)
          grid.contentView.scroll(to:.zero)
          grid.reflectScrolledClipView(grid.contentView)
        }
        let pair=Array(model.snapshot.all.prefix(2))
        model.smart=Model.SmartResult(["answer":"两本相关书目","ids":pair.map(\.id),"keywords":["测试"]],candidates:pair)
        model.refresh()
        await presented("list/library/2/fixture-00000")
        check(model.shown.count==2,"智能结果不混入关键词扩展")
        await preview("smart")
        model.clearSmart()
        await presented(all)
        await checkReturn("wall")
        await preview("wall")
        UserDefaults.standard.set(false,forKey:"grid")
        await checkReturn("list")
        await preview("list")
        UserDefaults.standard.set(true,forKey:"grid")
        model.page="wish"
        await presented("list/wish/0/-")
        await preview("empty")
        model.page="settings"
        await preview("settings")
        var pending=Book("pending")
        pending["isbn"]="9787536692930"
        pending["title"]="测试暂存"
        model.page="pending"
        model.commit([pending])
        await wait{model.shown.first?.id==pending.id}
        model.detail=pending.id
        model.moveToWish(model.shown)
        await wait{model.detail==nil && model.shown.isEmpty && model.snapshot.all.contains{$0.id==pending.id && $0["status"]=="wish"}}
        let moved=model.snapshot.all.filter{$0.id==pending.id}
        check(moved.count==1 && moved[0].trades.isEmpty && moved[0]["isbn"]==pending["isbn"],"加入想买")
        model.page="library"
        model.detail=item.id
        await presented("book/"+item.title)
        await preview("detail")
        for (name,n,volumes) in [("single",1,1),("former",0,1),("set",6,3)]{
          var draft=Book()
          draft["title"]="库存测试 "+name
          draft["douban"]="https://book.douban.com/subject/123/"
          draft.raw["volumes"]=volumes
          draft.trades=[trade(max(1,n))]
          if n==0{var sold=trade(1);sold["kind"]="卖出";draft.trades.append(sold)}
          model.commit([draft])
          await wait{model.snapshot.all.contains{$0.id==draft.id && $0.count==n}}
          model.detail=draft.id
          await presented("book/"+draft.title)
          if name=="single" {
            for (mode,key) in [("深色","dark"),("浅色","light"),("跟随系统","system")] {
              UserDefaults.standard.set(mode,forKey:"mode")
              await preview(key)
              let expected:NSAppearance.Name = mode=="深色" ? .darkAqua : .aqua
              let actual=window.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua])
              check(actual == (mode=="跟随系统" ? NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) : expected),"窗口外观 "+mode)
              if mode=="跟随系统"{check(NSApp.appearance==nil,"解除应用外观覆盖")}
            }
          }
          await preview(name)
        }
        model.detail=item.id
        model.edit=item
        await preview("edit")
        exit(0)
      }
      if loops == 0 {
        try! finish()
        return
      }
      try? await Task.sleep(for: .seconds(2))
      sample("idle")
      let start = now
      let cpu = clock()
      try? await Task.sleep(for: .seconds(4))
      measure("idle_CPU_pct", 100 * Double(clock() - cpu) / Double(CLOCKS_PER_SEC) / (now - start))
      sample("idle")
      NSApp.activate()
      try? await Task.sleep(for: .milliseconds(500))
      for _ in 0..<loops {
        NSApp.hide(nil)
        try? await Task.sleep(for: .milliseconds(300))
        if !NSApp.isHidden {
          print("hide unavailable")
          break
        }
        let t = now
        NSApp.unhide(nil)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        await wait { !NSApp.isHidden && self.window.isVisible }
        await presented(all)
        measure("warm_ms", (now - t) * 1000)
        try? await Task.sleep(for: .milliseconds(300))
      }
      print("scroll", window.occlusionState.rawValue)
      fflush(stdout)
      await scrolling()
      try? await Task.sleep(for: .milliseconds(500))
      for i in 0..<loops {
        let target = 9900 + i
        let title = "藏书测试第\(target)卷"
        let id = String(format: "fixture-%05d", target)
        let expected = "list/library/1/" + id
        await time("search_ms", expected) { model.query = title }
        check(model.shown.first?.title == title, "书名查询")
        await time("detail_ms", "book/" + title) { model.detail = id }
        await time("back_ms", expected) { model.detail = nil }
        await time("isbn_ms", "list/library/1/fixture-00000") {
          model.query = model.snapshot.all[0]["isbn"]
        }
        await time("clear_ms", all) { model.query = "" }
        await time("filter_ms", "list/library/3333/fixture-00001") { model.filter = "在读" }
        await time("filter_reset_ms", all) { model.filter = "全部" }
        await time("switch_ms", "list/wish/0/-") { model.page = "wish" }
        await time("switch_ms", all) { model.page = "library" }
      }
      for i in 0..<loops {
        var draft = Book()
        draft["title"] = "验收新增第\(i)册"
        draft["author"] = "测试作者"
        for label in ["insert_ms", "edit_ms"] {
          saveDraft = nil
          model.edit = draft
          await wait { self.saveDraft != nil }
          try? await Task.sleep(for: .milliseconds(120))
          await time(label, "book/" + draft.title) {
            self.commitStart = now
            self.commitLabel = "commit_" + label
            self.saveDraft!()
          }
          saveDraft = nil
          check(
            model.edit == nil && model.current?.id == draft.id
              && model.current?.title == draft.title, "保存")
          await wait { self.window.attachedSheet == nil }
          try? await Task.sleep(for: .milliseconds(100))
          draft = model.current!
          draft["title"] = "验收修改第\(i)册"
        }
      }
      let disk = try! await model.store.reload()
      check(
        disk.all.count == 10000 + loops && disk.count == loops
          && disk.all.filter { $0.title.hasPrefix("验收修改第") }.count == loops, "写入回读")
      try? await Task.sleep(for: .seconds(3))
      sample("post_idle")
      try! finish()
    }
  }
#endif
