import AppKit
import SQLite3
typealias J = [String:Any]
typealias U = URL
let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
let backup = home.appendingPathComponent("ChituRecall/Backups")
struct Problem: LocalizedError {
 let message:String
 init(_ s:String){message=s}
 var errorDescription:String? {message}
}
func check(_ ok:Bool,_ msg:String)throws {if !ok {throw Problem(msg)}}
func json(_ d:Data)throws->J {
 guard let j = try JSONSerialization.jsonObject(with:d) as? J else {throw Problem("Invalid settings file.")}
 return j
}
func encode(_ j:J)throws->Data {try JSONSerialization.data(withJSONObject:j,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])}
func name(_ j:J)->String { ((j["printerinfo"] as? J)?["machinename"] as? J)?["currentvalue"] as? String ?? "" }
func snap(_ j:J)throws->J {
 guard let ms=j["material"] as? [J], let i=j["current_material"] as? Int,ms.indices.contains(i),let ps=ms[i]["slice"] as? [J],let k=ms[i]["current_slice"] as? Int,ps.indices.contains(k),let mn=ms[i]["name"] as? String, let pn=ps[k]["name"] as? String,!name(j).isEmpty else {throw Problem("Unknown printer format.")}
 var result:J=["format":1,"printer":name(j),"material":mn,"profile":pn]
 for g in ["resin","print","advanced"] {
 guard let group=ps[k][g] as? J else {throw Problem("Missing "+g)}
 result[g]=group.compactMapValues{($0 as? J)?["currentvalue"]}
 }
 return result
}
func value(_ d:J,_ g:String,_ k:String)->String {
 guard let v=(d[g] as? J)?[k] as? NSNumber else {return "?"}
 return String(format:"%.5g",v.doubleValue)
}
func resinLabel(_ d:J)->String {
 let r=d["resin"] as? J ?? [:]
 let color=String(format:"#%06X",((r["color"] as? NSNumber)?.intValue ?? 0)&0xffffff)
 return "\(r["name"] ?? "?")  •  \(r["resintype"] ?? "?")\nColor \(color)   •   Cost \(value(d,"resin","resincost"))"
}
func label(_ d:J)->String {
 let p="print",a="advanced"
 return "\(d["printer"] ?? "")\n\(d["profile"] ?? "")\n\(resinLabel(d))\n\(value(d,p,"layerheight")) mm   •   \(value(d,p,"normalexposuretime")) s exposure\n\(value(d,p,"bottomlayercount")) bottom layers at \(value(d,p,"bottomlayerexposuretime")) s\nPWM normal / bottom   \(value(d,a,"normallightintensitypwm")) / \(value(d,a,"bottomlightintensitypwm"))"
}
func merge(_ j:J,_ d:J)throws->J {
 let old=try snap(j)
 try check(d["format"] as? Int == 1 && name(j)==d["printer"] as? String && old["material"] as? String == d["material"] as? String,"Printer or resin group mismatch.")
 var out=j,ms=j["material"] as! [J]
 let i=j["current_material"] as! Int
 var ps=ms[i]["slice"] as! [J]
 let matches=ps.indices.filter{ps[$0]["name"] as? String == d["profile"] as? String}
 try check(matches.count==1,"Profile was removed, renamed or duplicated. No changes made.")
 let k=matches[0]
 for g in ["print","advanced","resin"] {
 guard var group=ps[k][g] as? J,let settings=d[g] as? J else {throw Problem("Invalid snapshot.")}
 try check(Set(settings.keys)==Set(group.compactMapValues{($0 as? J)?["currentvalue"]}.keys),"Settings format changed. No changes made.")
 for (key,v) in settings {
 guard var field=group[key] as? J,let cur=field["currentvalue"] else {throw Problem(key)}
 if (cur as? NSObject)?.isEqual(v)==true {continue}
 if let num=v as? NSNumber,let cv=cur as? NSNumber {
 try check(CFGetTypeID(num)==CFGetTypeID(cv),"Wrong type for "+key)
 if let lo=field["minvalue"] as? NSNumber,let hi=field["maxvalue"] as? NSNumber,lo.doubleValue<hi.doubleValue {
 try check(num.doubleValue>=lo.doubleValue-0.00001 && num.doubleValue<=hi.doubleValue+0.00001,"Out of range: "+key)
 }
 }else {try check(v is String && cur is String,"Unsupported change: "+key)}
 field["currentvalue"]=v;group[key]=field
 }
 ps[k][g]=group
 }
 ms[i]["slice"]=ps;ms[i]["current_slice"]=k;out["material"]=ms
 return out
}
func dialog(_ title:String,_ detail:String,_ buttons:[String]=["OK"])->Int {
 let a=NSAlert();a.messageText=title;a.informativeText=detail
 for b in buttons {a.addButton(withTitle:b)}
 if buttons.last=="Cancel"{a.buttons.last?.keyEquivalent="\u{1b}"}
 return a.runModal().rawValue-1000
}
func closed()throws {
 guard let apps=NSWorkspace.shared.runningApplications as [NSRunningApplication]?,apps.contains(where:{$0.processIdentifier==ProcessInfo.processInfo.processIdentifier}) else {throw Problem("Cannot verify running apps.")}
 try check(!apps.contains{ $0.bundleIdentifier=="com.cbd.chitubox2025" || $0.localizedName?.uppercased().hasPrefix("CHITUBOX")==true },"Quit CHITUBOX with ⌘Q before restoring. Saving a snapshot does not require quitting.")
}
func configs()throws->[U] {
 let root=home.appendingPathComponent("Chitubox_2025/default_account")
 let dirs=try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil).map{$0.appendingPathComponent("interaction/saved_machine_config")}.filter{fm.fileExists(atPath:$0.path)}
 try check(dirs.count==1,"Expected one CHITUBOX 2025 settings folder.")
 return try fm.contentsOfDirectory(at:dirs[0],includingPropertiesForKeys:nil).filter{$0.pathExtension=="cfgx"}.sorted{$0.path<$1.path}
}
func replace(_ file:U,_ before:Data,_ after:J,_ folder:U,live:Bool)throws->U {
 let data=try encode(after)
 _=try snap(json(data))
 try fm.createDirectory(at:folder,withIntermediateDirectories:true)
 let url=folder.appendingPathComponent("\(UUID().uuidString)-"+file.lastPathComponent)
 try before.write(to:url,options:.withoutOverwriting)
 let saved=try Data(contentsOf:url)
 if live {try closed()}
 let now=try Data(contentsOf:file)
 try check(saved==before && now==before && file.resolvingSymlinksInPath().standardizedFileURL==file.standardizedFileURL,"Settings changed or file redirected. Restore cancelled.")
 try data.write(to:file,options:.atomic)
 let actual=try Data(contentsOf:file)
 try check(actual==data,"Could not verify write. Backup: "+url.path)
 return url
}
func capture(_ file:U)throws->J {
 let a=try Data(contentsOf:file)
 Thread.sleep(forTimeInterval:0.3)
 let b=try Data(contentsOf:file)
 try check(a==b,"CHITUBOX is updating the settings. Retry after Apply to Project finishes.")
 return try snap(json(b))
}
func run()throws {
 let panel=NSOpenPanel()
 panel.allowedFileTypes=["chitubox"];panel.prompt="Choose Project";panel.message="Click Apply to Project first. You can save a snapshot while CHITUBOX is open. "
 guard panel.runModal() == .OK,let project=panel.url else{return}
 try check(project.pathExtension.lowercased()=="chitubox","Choose a .chitubox project.")
 let side=project.appendingPathExtension("printsettings")
 let exists=fm.fileExists(atPath:side.path)
 let stored=exists ? try json(Data(contentsOf:side)) : nil
 let files=try configs()
 let snapshots=try files.map{try snap(json(Data(contentsOf:$0)))}
 let names=snapshots.map{$0["printer"] as! String}
 let picker=NSPopUpButton(frame:NSRect(x:0,y:0,width:310,height:28))
 picker.addItems(withTitles:names)
 if let n=stored?["printer"] as? String {picker.selectItem(withTitle:n)}
 let alert=NSAlert();alert.messageText="Which printer did you use?"
 alert.informativeText="Choose the printer whose current settings belong to this project."
 alert.accessoryView=picker;alert.addButton(withTitle:"Continue");alert.addButton(withTitle:"Cancel")
 guard alert.runModal() == .alertFirstButtonReturn else{return}
 let choice=picker.indexOfSelectedItem
 guard names.indices.contains(choice) else{return}
 let d=try capture(files[choice])
 try check(d["printer"] as? String == names[choice],"Printer selection changed.")
 guard dialog(monitor==nil ? "Save & watch this folder?" : "Save these settings?",label(d)+"\n\n"+side.lastPathComponent+"\n\nCheck the values above against CHITUBOX. If they differ, cancel and click Apply to Project first.",["Save","Cancel"])==0 else{return}
 let verified=try capture(files[choice])
 try check(NSDictionary(dictionary:d).isEqual(to:verified),"Settings changed while you were reviewing them. Please retry.")
 if let old=stored {
 let latest=try json(Data(contentsOf:side))
 try check(NSDictionary(dictionary:old).isEqual(to:latest),"The snapshot changed. Please reopen it.")
 }
 let data=try encode(d)
 if exists {
 let prev=side.appendingPathExtension(UUID().uuidString+".previous")
 try fm.copyItem(at:side,to:prev)
 try data.write(to:side,options:.atomic)
 }else{try data.write(to:side,options:.withoutOverwriting)}
 if monitor==nil {
 let watch=try Watch(project.deletingLastPathComponent(),files[choice])
 installWatch(watch)
 _=dialog("Settings saved","Remember Chit is watching this folder for saves and Save As. Stop before switching printers. Double-click the .printsettings file next time.")
 }else{_=dialog("Settings saved","Your current watcher has not changed.")}

}
func test()throws {
 let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
 try fm.createDirectory(at:dir,withIntermediateDirectories:true)
 defer {try? fm.removeItem(at:dir)}
 for file in try configs(){
 let copy=dir.appendingPathComponent(file.lastPathComponent)
 try fm.copyItem(at:file,to:copy)
 let original=try Data(contentsOf:copy),j=try json(original),snap1=try snap(j)
 let d=try json(encode(snap1))
 let liveRead=try capture(file)
 try check(NSDictionary(dictionary:d).isEqual(to:liveRead),"Live capture failed")
 var altered=j,ms=j["material"] as! [J]
 let i=j["current_material"] as! Int
 var ps=ms[i]["slice"] as! [J]
 let k=ms[i]["current_slice"] as! Int
 var group=ps[k]["print"] as! J,field=group["normalexposuretime"] as! J
 field["currentvalue"]=9.25;group["normalexposuretime"]=field;ps[k]["print"]=group
 var resin=ps[k]["resin"] as! J
 for (key,val) in ["name":"AnyCubicToughPro2.0","resintype":"Tough","color":6842472,"resincost":22.0] as J {
 var prop=resin[key] as! J; prop["currentvalue"]=val;resin[key]=prop
 }
 ps[k]["resin"]=resin;ms[i]["slice"]=ps;altered["material"]=ms
 let custom=try snap(altered)
 let updated=try merge(j,custom)
 try check(NSDictionary(dictionary:updated).isEqual(to:altered),"Resin change failed")
 ms[i]["slice"]=ps;ms[i]["current_slice"]=(k+1)%ps.count;altered["material"]=ms
 let dirty=try encode(altered);try dirty.write(to:copy)
 let restored=try merge(json(dirty),d)
 let saved=try replace(copy,dirty,restored,dir,live:false)
 let back=try Data(contentsOf:saved),result=try json(Data(contentsOf:copy))
 try check(back==dirty && NSDictionary(dictionary:result).isEqual(to:j),"Round trip failed")
 var bad=d;bad["printer"]="wrong"
 let rejected=try? merge(j,bad)
 try check(rejected==nil,"Mismatch accepted")
 print("PASS",name(j),ps.count)
 }
}
struct Stamp: Equatable {
 let size:UInt64, inode:UInt64, date:Date
 init(_ url:U)throws {
 let a=try fm.attributesOfItem(atPath:url.path)
 guard a[.type] as? FileAttributeType == .typeRegular,let d=a[.modificationDate] as? Date,let n=a[.size] as? NSNumber,let id=a[.systemFileNumber] as? NSNumber else {throw Problem("Expected a regular file.")}
 size=n.uint64Value;date=d;inode=id.uint64Value
 }
}
func scan(_ dir:U)throws->[U:Stamp] {
 var result=[U:Stamp]()
 for u in try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) where u.pathExtension.lowercased()=="chitubox" {
 if let a=try? Stamp(u){result[u]=a}
 }
 return result
}
func recentSave(_ file:U,_ project:U,_ date:Date)->Bool {
 let path=file.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("kvcofnig.dat")
 var db:OpaquePointer?,stmt:OpaquePointer?
 defer{sqlite3_finalize(stmt);sqlite3_close(db)}
 guard sqlite3_open_v2(path.path,&db,SQLITE_OPEN_READONLY,nil)==SQLITE_OK else{return false}
 sqlite3_busy_timeout(db,200)
 guard sqlite3_prepare_v2(db,"SELECT UPDATE_TIME,NearHistory FROM NearHistoryEx ORDER BY UPDATE_TIME DESC LIMIT 10",-1,&stmt,nil)==SQLITE_OK else{return false}
 while sqlite3_step(stmt)==SQLITE_ROW {
 let timestamp=Double(sqlite3_column_int64(stmt,0))
 let n=Int(sqlite3_column_bytes(stmt,1))
 if abs(timestamp-date.timeIntervalSince1970)<6,n>12,let ptr=sqlite3_column_blob(stmt,1){
 let bytes=Data(bytes:ptr.advanced(by:12),count:n-12).prefix(while:{$0 != 0})
 if String(data:bytes,encoding:.utf8)==project.path{return true}
 }
 }
 return false
}
final class Watch {
 let dir:U,file:U,printer:String
 var history=home.appendingPathComponent("ChituRecall/Snapshot History")
 var seen:[U:Stamp],pending=[U:(Stamp,Date,Data,Data?)]()
 var status="Waiting for a project save"
 var verifyHistory=false
 var lastActive=Date.distantPast
 let only:U?
 func listing()throws->[U:Stamp]{
 if let p=only { if !fm.fileExists(atPath:p.path){return [:]};return [p:try Stamp(p)] }
 return try scan(dir)
 }
 init(_ folder:U,_ profile:U,only:U?=nil)throws {
 self.only=only
 dir=folder;file=profile;printer=try capture(profile)["printer"] as! String
 seen=[:];seen=try listing()
 }
 func tick(_ now:Date,active:Bool)throws {
 let current=try listing()
 if active {lastActive=now}
 let changed=current.filter{seen[$0.key] != $0.value}
 for p in Array(pending.keys) where current[p]==nil {pending[p]=nil}
 guard active || !pending.isEmpty || now.timeIntervalSince(lastActive)<4 else {seen=current;if !status.hasPrefix("Saved"){status="Waiting for CHITUBOX"};return}
 if changed.count>1 {seen=current;pending.removeAll();throw Problem("Multiple projects changed together. Check them manually.")}
 for (p,s) in changed {
 seen[p]=s;pending[p]=nil
 let side=p.appendingPathExtension("printsettings")
 if fm.fileExists(atPath:side.path){_=try Stamp(side)}
 let previous=fm.fileExists(atPath:side.path) ? try Data(contentsOf:side) : nil
 if let data=previous {
 _=try Stamp(side)
 let saved=try json(data)
 try check(saved["printer"] as? String==printer && saved["format"] as? Int==1 && saved["print"] is J,"Existing snapshot has another printer or format. Left untouched.")
 }
 let data=try encode(snap(json(Data(contentsOf:file))))
 pending[p]=(s,now,data,previous)
 status="Checking "+p.lastPathComponent
 }
 for p in Array(pending.keys) {
 guard let (s,t,data,previous)=pending[p],now.timeIntervalSince(t)>=2 else{continue}
 pending[p]=nil
 if verifyHistory && previous==nil && !recentSave(file,p,s.date){throw Problem("Cannot confirm a CHITUBOX save for "+p.lastPathComponent+". Use Save Settings manually.")}
 let handle=try FileHandle(forReadingFrom:p);defer{handle.closeFile()}
 try check(s.size>24 && handle.readData(ofLength:4)==Data([67,18,35,171]),"Unrecognized project header. Use manual capture.")
 let d=try capture(file)
 let fresh=try encode(d)
 try check(d["printer"] as? String==printer && data==fresh,"Printer settings changed during save. Use Update Snapshot.")
 let side=p.appendingPathExtension("printsettings")
 let latest=try Stamp(p)
 try check(latest==s,"Project still changing. Save again.")
 if let old=previous {
 _=try Stamp(side)
 let checkData=try Data(contentsOf:side)
 try check(old==checkData,"Snapshot changed externally. No overwrite.")
 if old != data {
 let folder=history
 let dest=folder
 try fm.createDirectory(at:dest,withIntermediateDirectories:true)
 try old.write(to:dest.appendingPathComponent(UUID().uuidString+"-"+String(side.lastPathComponent.prefix(46))+".previous"),options:.withoutOverwriting)
 }
 try data.write(to:side,options:.atomic)
 }else{try data.write(to:side,options:.withoutOverwriting)}
 status="Saved "+p.lastPathComponent+"  •  "+DateFormatter.localizedString(from:now,dateStyle:.none,timeStyle:.medium)
 }
 }
}
let licenseSummary = "Free for personal and commercial use. No redistribution or resale. See License.txt for full terms."
let product = "Remember Chit"
let tagline = "You got the print right. Now what the Chit were those settings?"
let credit = "Original idea and product design by Jerry W. Jewell\nDeveloped with OpenAI Codex"
let rights = "© 2026 Jerry W. Jewell. All rights reserved."
func introduction(_ setup:Bool)->Bool {
 let a=NSAlert()
 a.messageText=product+"  •  "+(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Beta")
 let steps="\n\nChoose a folder and printer once. In CHITUBOX, click Apply to Project and save as usual. Remember Chit saves a .printsettings file beside your project. Double-click it to restore your settings.\n\n"
 a.informativeText = tagline + steps + [credit,rights,"",licenseSummary].joined(separator:"\n")
 a.addButton(withTitle:setup ? "Choose Watch Folder…" : "OK")
 if setup {a.addButton(withTitle:"Cancel").keyEquivalent="\u{1b}"}
 let accepted = a.runModal() == .alertFirstButtonReturn
 if accepted {UserDefaults.standard.set(true,forKey:"rememberChitWelcomeShown")}
 return accepted
}
final class Monitor:NSObject {
 let w:Watch
 let icon=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
 let message=NSMenuItem(title:"Waiting for a project save",action:nil,keyEquivalent:"")
 var timer:Timer?
 init(_ watch:Watch){w=watch;w.verifyHistory=true;super.init()}
 func start(){
 let menu=NSMenu()
 for line in [w.printer,w.only?.lastPathComponent ?? w.dir.path]{menu.addItem(withTitle:line,action:nil,keyEquivalent:"")}
 menu.addItem(message);menu.addItem(.separator())
 for (title,sel) in [("Open Project…",#selector(openProject)),("Change Watch Folder…",#selector(changeFolder)),("Save Settings…",#selector(manual)),("About Remember Chit…",#selector(about)),("Stop watching and quit",#selector(stop))]{
 let item=menu.addItem(withTitle:title,action:sel,keyEquivalent:"");item.target=self
 }
 icon.button?.title=product;icon.menu=menu
 timer=Timer.scheduledTimer(withTimeInterval:0.65,repeats:true){[weak self] _ in self?.poll()}
 }
 func poll(){
 do{
 let active=NSWorkspace.shared.runningApplications.contains{$0.bundleIdentifier=="com.cbd.chitubox2025"}
 try w.tick(Date(),active:active)
 message.title=w.status;icon.button?.title=w.status.hasPrefix("Saved") ? product+" ✓" : product
 }catch{
 timer?.invalidate();w.pending.removeAll()
 icon.button?.title=product+" !";message.title="Paused"
 NSApp.activate(ignoringOtherApps:true)
 if dialog("Auto capture paused",error.localizedDescription+"\nCheck the settings and save again after resuming.",["Resume","Quit"])==1 {stop();return}
 do {w.seen=try w.listing();w.status="Waiting for a new save";start()}catch{_=dialog("Cannot watch folder",error.localizedDescription);stop()}
 }
 }
 @objc func about(){NSApp.activate(ignoringOtherApps:true);_=introduction(false)}
 @objc func openProject(){
 NSApp.activate(ignoringOtherApps:true)
 let panel=NSOpenPanel();panel.allowedFileTypes=["chitubox","printsettings"];panel.directoryURL=w.dir
 if panel.runModal() == .OK,let u=panel.url{(NSApp.delegate as? Receiver)?.handle([u])}
 }
 @objc func changeFolder(){
 NSApp.activate(ignoringOtherApps:true)
 do{try begin()}catch{_=dialog("Cannot change folder",error.localizedDescription)}
 }
 @objc func stop(){NSApp.terminate(nil)}
 @objc func manual(){NSApp.activate(ignoringOtherApps:true);do{try run()}catch{_=dialog(product,error.localizedDescription)}}
}
var monitor:Monitor?
func installWatch(_ w:Watch){
 monitor?.timer?.invalidate()
 if let old=monitor {NSStatusBar.system.removeStatusItem(old.icon)}
 monitor=Monitor(w);monitor?.start();NSApp.setActivationPolicy(.accessory)
 UserDefaults.standard.set([w.dir.path,w.file.path,w.printer],forKey:"watchSelection")
}
func previousWatch(_ saved:[String]?,_ files:[U])->Watch?{
 guard let saved=saved,saved.count==3,let file=files.first(where:{$0.path==saved[1]}),
 let w=try? Watch(U(fileURLWithPath:saved[0],isDirectory:true),file),w.printer==saved[2] else{return nil}
 return w
}
func begin()throws {
 let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.directoryURL=monitor?.w.dir;panel.prompt="Choose Watch Folder";panel.message="Select the folder where you save .chitubox files. Subfolders are excluded."
 guard panel.runModal() == .OK,let dir=panel.url else{return}
 let files=try configs(),names=try files.map{try name(json(Data(contentsOf:$0)))}
 try check(!files.isEmpty && Set(names).count==names.count,"Expected unique printer names.")
 let a=NSAlert(),picker=NSPopUpButton(frame:NSRect(x:0,y:0,width:320,height:28))
 picker.addItems(withTitles:["Choose printer…"]+names);a.accessoryView=picker
 a.messageText="Which printer will you use?"
 a.informativeText="All new or changed projects directly in this folder will use this printer while CHITUBOX runs. Click Apply to Project before saving. Stop Remember Chit before switching printers or copying files here."
 a.addButton(withTitle:"Start Watching");a.addButton(withTitle:"Cancel")
 guard a.runModal() == .alertFirstButtonReturn,picker.indexOfSelectedItem>0 else{return}
 if let old=monitor {
 try old.w.tick(Date(),active:!NSRunningApplication.runningApplications(withBundleIdentifier:"com.cbd.chitubox2025").isEmpty)
 try check(old.w.pending.isEmpty,"A save is still in progress. Wait for it to finish and try again.")
 }
 let w=try Watch(dir,files[picker.indexOfSelectedItem-1])
 installWatch(w)
}
func exercise()throws{
 let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
 try fm.createDirectory(at:dir,withIntermediateDirectories:true)
 defer{try? fm.removeItem(at:dir)}
 let p=dir.appendingPathComponent("Example.chitubox"),side=p.appendingPathExtension("printsettings")
 let f=dir.appendingPathComponent("test.cfgx")
 guard let source=try configs().last else {throw Problem("No printers")}
 try fm.copyItem(at:source,to:f)
 let saved=[dir.path,f.path,try name(json(Data(contentsOf:f)))]
 let resumed=previousWatch(saved,[f])
 try check(resumed?.dir.path==dir.path && previousWatch(nil,[f])==nil && previousWatch(saved,[])==nil && previousWatch([dir.path,f.path,"wrong"],[f])==nil && previousWatch([dir.appendingPathComponent("missing").path,f.path,saved[2]],[f])==nil,"Watch preferences failed")
 print("PASS resume and missing folder or printer fallback")
 let w=try Watch(dir,f);w.history=dir.appendingPathComponent("History")
 let t=Date()
 if let sample=ProcessInfo.processInfo.environment["RECALL_TEST_PROJECT"] {
 let testFile=dir.appendingPathComponent("Front1.chitubox")
 try fm.copyItem(at:U(fileURLWithPath:sample),to:testFile)
 try w.tick(t-4,active:true);try w.tick(t-1,active:true)
 let realPair=try projectPair(U(fileURLWithPath:sample).appendingPathExtension("printsettings"))
 let recovered=try json(Data(contentsOf:realPair.1))
 let printerFiles=try configs().filter{try name(json(Data(contentsOf:$0)))==recovered["printer"] as? String}
 try check(printerFiles.count==1,"Wrong profile match")
 let merged=try merge(json(Data(contentsOf:printerFiles[0])),recovered)
 let recoveredCopy=try snap(merged)
 try check(NSDictionary(dictionary:recoveredCopy).isEqual(to:recovered),"Pair mismatch")
 print("PASS actual saved pair",realPair.0.lastPathComponent)
 let actual=try json(Data(contentsOf:testFile.appendingPathExtension("printsettings")))
 let expected=try capture(source)
 try check(NSDictionary(dictionary:actual).isEqual(to:expected),"Live project copy failed")
 print("PASS project copy",label(actual))
 }
 var data=Data([67,18,35,171])+Data(repeating:0,count:800)
 try data.write(to:p)
 try w.tick(t,active:true)
 try check(!fm.fileExists(atPath:side.path),"Premature snapshot")
 try w.tick(t+3,active:true)
 let old=try Data(contentsOf:side)
 let (paired,settings)=try projectPair(side)
 try check(paired==p && settings==side,"Pair mismatch")
 let single=try Watch(dir,f,only:paired)
 let otherFile=dir.appendingPathComponent("Other.chitubox")
 try data.write(to:otherFile);try single.tick(t+3,active:true)
 try check(single.pending.isEmpty,"Unrelated file picked up")
 try fm.removeItem(at:otherFile)
 print("PASS paired open and single-project filtering")
 var d=try json(old);var r=d["resin"] as! J;r["resincost"]=23.25;d["resin"]=r
 try encode(merge(json(Data(contentsOf:f)),d)).write(to:f)
 data.append(2);try data.write(to:p,options:.atomic)
 try w.tick(t+4,active:true);try w.tick(t+7,active:false)
 let result=try json(Data(contentsOf:side))
 try check(NSDictionary(dictionary:d).isEqual(to:result),"Snapshot failed")
 let history=try fm.contentsOfDirectory(at:w.history,includingPropertiesForKeys:nil)
 let prior=try Data(contentsOf:history[0]);try check(prior==old,"History failed")
 d["printer"]="different";let other=try encode(d);try other.write(to:side)
 data.append(3);try data.write(to:p)
 do{try w.tick(t+8,active:true);throw Problem("Conflict not caught")}catch let e as Problem where e.message.contains("another printer"){}
 let preserved=try Data(contentsOf:side);try check(preserved==other,"Conflict overwritten")
 print("PASS automatic creation, delayed capture, atomic re-save, changed resin cost, history and wrong printer")
}

func projectPair(_ input:U)throws->(U,U){
 let p=input.pathExtension.lowercased()=="printsettings" ? input.deletingPathExtension():input
 try check(p.pathExtension.lowercased()=="chitubox","Choose a .chitubox project or its .chitubox.printsettings file.")
 let side=p.appendingPathExtension("printsettings")
 try check(fm.fileExists(atPath:p.path),"Matching project missing. Keep both files together with matching names.")
 _=try Stamp(p)
 return (p,side)
}
func quick(_ input:U)throws{
 let (project,side)=try projectPair(input)
 if !fm.fileExists(atPath:side.path) {
 if dialog("No saved settings yet",project.lastPathComponent+" has no snapshot. Open with the current CHITUBOX settings?",["Open without restoring","Cancel"])==0 {
 try check(launch(project),"CHITUBOX could not open the project.")
 }
 return
 }
 let stamp=try Stamp(project),ss=try Stamp(side)
 let raw=try Data(contentsOf:side),d=try json(raw)
 let files=try configs().filter{try name(json(Data(contentsOf:$0)))==d["printer"] as? String}
 try check(files.count==1,"Cannot identify one matching printer.")
 let file=files[0],before=try Data(contentsOf:file),j=try json(before),out=try merge(j,d)

 let same=NSDictionary(dictionary:j).isEqual(to:out)
 var warning=stamp.date>ss.date ? "The project is newer than its settings. Check these values carefully.\n\n":""
 warning+=label(d)+"\n\n"
 warning+=same ? "Settings already match. Verify the selected printer before slicing." : "This changes the shared profile and saves a backup. Verify the selected printer before slicing."
 warning+="\n\nWhile Remember Chit is running, it automatically saves settings for projects saved in this folder. Stop Remember Chit before switching printers."
 let apps=NSRunningApplication.runningApplications(withBundleIdentifier:"com.cbd.chitubox2025")
 if !same && !apps.isEmpty {
 warning+="\n\nRemember Chit will ask CHITUBOX to quit and reopen it. Respond to any save prompt within 60 seconds."
 }
 guard dialog(project.lastPathComponent,warning,["Restore Settings & Open Project","Cancel"])==0 else{return}
 if !same, let app=apps.first {
 try check(apps.count==1 && !app.isTerminated && app.terminate(),"Could not request a normal quit. No settings were restored.")
 let deadline=ProcessInfo.processInfo.systemUptime+60
 while !app.isTerminated && ProcessInfo.processInfo.systemUptime<deadline {
 RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))
 }
 try check(app.isTerminated,"CHITUBOX is still open. Restore cancelled.")
 try closed()
 }
 let latest=try Stamp(project),now=try Data(contentsOf:side),cfg=try Data(contentsOf:file)
 try check(latest==stamp && raw==now,"Project or snapshot changed. Please open it again.")
 if !same {try closed()}
 let current=try json(cfg),updated=try merge(current,d)
 if !NSDictionary(dictionary:current).isEqual(to:updated) {
 try check(!same,"Settings changed. Please open the file again.")
 _=try replace(file,cfg,updated,backup,live:true)
 }
 let w=try Watch(project.deletingLastPathComponent(),file)
 try check(launch(project),"Settings are ready but CHITUBOX could not launch. Open the project manually.")
 installWatch(w)
}
func launch(_ project:U)->Bool {
 NSWorkspace.shared.open([project],withAppBundleIdentifier:"com.cbd.chitubox2025",options:[],additionalEventParamDescriptor:nil,launchIdentifiers:nil)
}
final class Receiver:NSObject,NSApplicationDelegate {
 var requested=false,busy=false
 func application(_ sender:NSApplication,open urls:[URL]){
 requested=true
 DispatchQueue.main.async{self.handle(urls)}
 }
 func applicationDidFinishLaunching(_ notification:Notification){
 DispatchQueue.main.asyncAfter(deadline:.now()+0.35){if !self.requested{self.handle([])}}
 }
 func handle(_ urls:[U]){
 if busy {return}
 busy=true
 defer{busy=false}
 NSApp.activate(ignoringOtherApps:true)
 do{
 try check(urls.count<=1,"Open one project at a time.")
 if let url=urls.first{try quick(url)}
 else if let previous=previousWatch(UserDefaults.standard.stringArray(forKey:"watchSelection"),try configs()){
 installWatch(previous)
 if !UserDefaults.standard.bool(forKey:"rememberChitWelcomeShown"){_=introduction(false)}
 }else if introduction(true){try begin()}
 }catch{_=dialog(product,error.localizedDescription)}
 if monitor==nil {NSApp.terminate(nil)}
 }
}

if CommandLine.arguments.contains("--recover-copy") {
 let project=U(fileURLWithPath:CommandLine.arguments[2])
 let file=U(fileURLWithPath:CommandLine.arguments[3])
 let st=try Stamp(project)
 try check(recentSave(file,project,st.date),"History mismatch")
 let d=try capture(file)
 print("History confirmed",label(d))
 try encode(d).write(to:U(fileURLWithPath:CommandLine.arguments[4]),options:.withoutOverwriting)
} else if CommandLine.arguments.contains("--verify-pair") {
 let args=CommandLine.arguments
 let original=try json(Data(contentsOf:U(fileURLWithPath:args[2])))
 let desired=try snap(json(Data(contentsOf:U(fileURLWithPath:args[3]))))
 let updated=try merge(original,desired)
 let roundTrip=try snap(json(encode(updated)))
 try check(NSDictionary(dictionary:roundTrip).isEqual(to:desired),"Mismatch")
 print(label(roundTrip))
 try encode(desired).write(to:U(fileURLWithPath:args[4]),options:.withoutOverwriting)
} else if CommandLine.arguments.contains("--test"){try test();try exercise()} else {
 let app=NSApplication.shared,receiver=Receiver()
 app.setActivationPolicy(.regular);app.delegate=receiver
 withExtendedLifetime(receiver){app.run()}
}
