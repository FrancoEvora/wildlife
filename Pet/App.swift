import UIKit
import ARKit
import AVFoundation
import SceneKit

@main
class PetApp: UIResponder, UIApplicationDelegate {}

class PetScene: UIResponder, UIWindowSceneDelegate {
    var window:UIWindow?
    func scene(_ scene:UIScene, willConnectTo session:UISceneSession, options connectionOptions:UIScene.ConnectionOptions) {
        guard let scene=scene as? UIWindowScene else{return}
        let window=UIWindow(windowScene:scene)
        window.rootViewController=Room()
        self.window=window
        window.makeKeyAndVisible()
    }
}

func label(_ text:String, size:CGFloat, bold:Bool=false) -> UILabel {
    let l=UILabel()
    l.text=text
    l.font = .systemFont(ofSize:size,weight:bold ? .semibold:.regular)
    l.textColor=color(0x2C463F)
    l.textAlignment = .center
    l.adjustsFontSizeToFitWidth=true
    l.minimumScaleFactor=0.7
    return l
}
func control(_ title:String, icon:String, action:@escaping ()->Void) -> UIButton {
    var c=UIButton.Configuration.filled()
    c.baseBackgroundColor=color(0xFFFCF4,0.96)
    c.baseForegroundColor=color(0x24483F)
    c.image=UIImage(systemName:icon)
    c.imagePadding=6
    c.cornerStyle = .capsule
    if !title.isEmpty {c.title=title}
    c.titleTextAttributesTransformer=UIConfigurationTextAttributesTransformer { attrs in
        var a=attrs
        a.font=UIFont.systemFont(ofSize:14,weight:.semibold)
        return a
    }
    let b=UIButton(configuration:c,primaryAction:UIAction{_ in action()})
    b.titleLabel?.adjustsFontSizeToFitWidth=true
    b.titleLabel?.minimumScaleFactor=0.72
    return b
}
final class Room:UIViewController, ARSessionDelegate {
    let pet=Companion()
    let scene=SCNScene()
    let camera=SCNNode()
    let stage=SCNNode()
    let display=SCNView()
    let ball=SCNNode()
    let backdrop=CAGradientLayer()
    let header=UIView()
    let nameLabel=label("Toddy",size:37,bold:true)
    let info=label("",size:14,bold:true)
    let toolbar=UIStackView()
    let reticle=UIImageView(image:UIImage(systemName:"plus.circle"))
    let heart=UIImageView(image:UIImage(systemName:"heart.fill"))
    let photos=["photo1","photo2","photo3"].compactMap { name -> UIImage? in
        guard let path=Bundle.main.path(forResource:name,ofType:"webp") else{return nil}
        return UIImage(contentsOfFile:path)
    }
    lazy var album=control("",icon:"photo.on.rectangle"){[weak self] in self?.gallery()}
    lazy var mode=control("Na minha sala",icon:"arkit"){[weak self] in self?.switchMode()}
    lazy var center=control("",icon:"viewfinder"){[weak self] in self?.reposition()}
    lazy var call=control("Vem",icon:"pawprint.fill"){[weak self] in self?.come()}
    lazy var play=control("Bolinha",icon:"tennisball.fill"){[weak self] in self?.fetch()}
    lazy var cuddle=control("Carinho",icon:"heart.fill"){[weak self] in self?.caress()}
    lazy var sleep=control("Dormir",icon:"moon.stars.fill"){[weak self] in guard let self else{return};self.setSleep(!self.asleep)}
    var ar:ARSCNView?
    var link:CADisplayLink?
    var previous:Double=0
    var clock:Float=0
    var lovingUntil:Float=0
    var asleep=false
    var placed=true
    var floorID:UUID?
    var destination:V?
    var home:V?
    var carrying=false
    var runningForBall=false
    var turn:Float = -0.86

    var active:SCNView { ar ?? display }
    var inAR:Bool { ar != nil }
    var viewer:V { active.pointOfView?.presentation.simdWorldPosition ?? camera.simdPosition }
    override var preferredStatusBarStyle:UIStatusBarStyle { inAR ? .lightContent:.darkContent }

    override func viewDidLoad(){
        super.viewDidLoad()
        view.backgroundColor=color(0xF7EEE0)
        backdrop.colors=[color(0xECDCC6).cgColor,color(0xFBF3E5).cgColor,color(0xE2CDAF).cgColor]
        backdrop.locations=[0,0.57,1]
        view.layer.addSublayer(backdrop)
        display.backgroundColor = .clear
        display.antialiasingMode = .multisampling4X
        display.scene=scene
        display.isPlaying=true
        display.preferredFramesPerSecond=30
        view.addSubview(display)
        scene.rootNode.addChildNode(stage)
        scene.rootNode.addChildNode(pet.root)
        scene.rootNode.addChildNode(camera)
        camera.camera=SCNCamera()
        camera.camera?.zNear=0.01
        camera.camera?.zFar=30
        camera.camera?.fieldOfView=40
        camera.simdPosition=V(0,0.68,1.79)
        camera.simdLook(at:V(-0.042,0.24,0))
        display.pointOfView=camera
        let ambient=SCNLight()
        ambient.type = .ambient
        ambient.intensity=600
        ambient.color=color(0xFFF9F4)
        scene.rootNode.part().light=ambient
        let sun=scene.rootNode.part(V(-2,4,3))
        sun.light=SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity=730
        sun.simdLook(at:.zero)
        let rim=scene.rootNode.part(V(1,2,-3))
        rim.light=SCNLight()
        rim.light?.type = .directional
        rim.light?.intensity=340
        rim.simdLook(at:.zero)
        let mat=SCNBox(width:0.90,height:0.019,length:0.72,chamferRadius:0.009)
        let blanket=stage.part(V(0,-0.011,0),mat,0x65B5DB)
        blanket.eulerAngles.y=0.27
        let edge=SCNBox(width:0.91,height:0.008,length:0.73,chamferRadius:0.004)
        blanket.part(V(0,-0.006,0),edge,0xADD0BB)
        let shade=stage.softShadow(width:1.44,depth:1.18)
        shade.simdPosition.y = -0.024
        ball.oval(.zero,V(repeating:0.034),0xEA693B)
        ball.part(.zero,SCNTorus(ringRadius:0.033,pipeRadius:0.002),0xFFF7D0).eulerAngles.x=0.6
        scene.rootNode.addChildNode(ball)
        ball.isHidden=true
        pet.root.eulerAngles.y=turn
        setupUI()
        gestures(display)
        NotificationCenter.default.addObserver(self,selector:#selector(pause),name:UIApplication.willResignActiveNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(resume),name:UIApplication.didBecomeActiveNotification,object:nil)
        garden()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-petTest") { checkInteraction() }
        #endif
    }
    #if targetEnvironment(simulator)
    func checkInteraction(){
        let folder=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
        func snapshot(_ name:String){
            let image=display.snapshot()
            try? image.jpegData(compressionQuality:0.89)?.write(to:folder.appendingPathComponent(name+".jpg"))
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+5){
            snapshot("first")
            self.caress()
            DispatchQueue.main.asyncAfter(deadline:.now()+1){
                snapshot("happy")
                self.setSleep(true)
                DispatchQueue.main.asyncAfter(deadline:.now()+2){
                    snapshot("sleep")
                    self.fetch()
                    DispatchQueue.main.asyncAfter(deadline:.now()+5){
                        self.reposition()
                        if self.placed && !self.asleep && self.pet.root.parent != nil {
                            try? "OK".write(to:folder.appendingPathComponent("done"),atomically:true,encoding:.utf8)
                        }
                    }
                }
            }
        }
    }
    #endif
    func setupUI(){
        header.backgroundColor=color(0xFFFBF2,0.95)
        header.layer.cornerRadius=23
        header.layer.cornerCurve = .continuous
        view.addSubview(header)
        header.addSubview(nameLabel)
        nameLabel.font=UIFont(name:"Georgia-Bold",size:32)
        header.addSubview(album)
        album.accessibilityLabel="Fotos do Toddy"
        album.isHidden=photos.isEmpty
        if let first=photos.first {
            album.configuration=nil
            album.setImage(first.withRenderingMode(.alwaysOriginal),for:.normal)
            album.imageView?.contentMode = .scaleAspectFill
            album.layer.cornerRadius=19
            album.clipsToBounds=true
        }
        header.addSubview(center)
        center.accessibilityLabel="Reposicionar"
        view.addSubview(mode)
        mode.configuration?.baseBackgroundColor=color(0x164C43)
        mode.configuration?.baseForegroundColor = .white
        view.addSubview(info)
        info.backgroundColor=color(0xFFFCF5,0.95)
        info.numberOfLines=2
        info.layer.cornerRadius=20
        info.clipsToBounds=true
        toolbar.axis = .horizontal
        toolbar.distribution = .fillEqually
        toolbar.spacing=5
        toolbar.backgroundColor=color(0xFFFCF5,0.97)
        toolbar.layer.cornerRadius=25
        toolbar.layer.cornerCurve = .continuous
        toolbar.isLayoutMarginsRelativeArrangement=true
        toolbar.directionalLayoutMargins = .init(top:6,leading:4,bottom:6,trailing:4)
        for b in [call,play,cuddle,sleep] {
            b.configuration?.imagePlacement = .top
            b.configuration?.contentInsets = .init(top:6,leading:2,bottom:6,trailing:2)
            b.configuration?.baseBackgroundColor = .clear
            toolbar.addArrangedSubview(b)
        }
        cuddle.configuration?.baseForegroundColor=color(0xB8533F)
        view.addSubview(toolbar)
        reticle.tintColor = .white
        reticle.layer.shadowOpacity=0.4
        reticle.layer.shadowRadius=4
        reticle.layer.shadowOffset = .zero
        view.addSubview(reticle)
        heart.tintColor=color(0xE76B50)
        heart.alpha=0
        view.addSubview(heart)
    }
    override func viewDidLayoutSubviews(){
        super.viewDidLayoutSubviews()
        let w=view.bounds.width, h=view.bounds.height
        let top=view.safeAreaInsets.top+12, bottom=h-view.safeAreaInsets.bottom-12
        let margin:CGFloat=16
        display.frame=view.bounds
        ar?.frame=view.bounds
        backdrop.frame=view.bounds
        header.frame=CGRect(x:margin,y:top,width:w-2*margin,height:62)
        nameLabel.frame=CGRect(x:54,y:0,width:header.bounds.width-108,height:62)
        album.frame=CGRect(x:9,y:9,width:44,height:44)
        center.frame=CGRect(x:header.bounds.width-54,y:8,width:46,height:46)
        toolbar.frame=CGRect(x:margin,y:bottom-82,width:w-2*margin,height:82)
        mode.frame=CGRect(x:(w-182)/2,y:bottom-141,width:182,height:48)
        info.frame=CGRect(x:margin,y:top+76,width:w-2*margin,height:46)
        reticle.frame=CGRect(x:w/2-21,y:h/2-21,width:42,height:42)
        camera.camera?.fieldOfView = CGFloat(2*atan(0.371*h/(1.79*w))*180/CGFloat.pi)
    }
    func gestures(_ v:UIView){
        let tap=UITapGestureRecognizer(target:self,action:#selector(tapped(_:)))
        let pan=UIPanGestureRecognizer(target:self,action:#selector(stroked(_:)))
        v.addGestureRecognizer(tap)
        v.addGestureRecognizer(pan)
    }
    func gallery(){
        guard !photos.isEmpty else{return}
        let gallery=Gallery(images:photos)
        present(gallery,animated:true)
    }
    override func viewDidAppear(_ animated:Bool){
        super.viewDidAppear(animated)
        resume()
    }
    override func viewWillDisappear(_ animated:Bool){
        super.viewWillDisappear(animated)
        pause()
    }
    @objc func pause(){
        link?.invalidate()
        link=nil
        ar?.session.pause()
        display.isPlaying=false
    }
    @objc func resume(){
        guard view.window != nil,link==nil else{return}
        previous=0
        link=CADisplayLink(target:self,selector:#selector(tick(_:)))
        link?.preferredFramesPerSecond=30
        link?.add(to:.main,forMode:.common)
        display.isPlaying = !inAR
        if inAR { startTracking() }
    }
    func switchMode(){
        if inAR { garden();return }
        guard ARWorldTrackingConfiguration.isSupported else {
            info.text="Este dispositivo oferece o modo sem câmera."
            return
        }
        switch AVCaptureDevice.authorizationStatus(for:.video) {
        case .authorized: enterAR()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for:.video){ [weak self] ok in
                DispatchQueue.main.async {
                    if ok {self?.enterAR()} else { self?.cameraDenied() }
                }
            }
        default: cameraDenied()
        }
    }
    func cameraDenied(){
        let alert=UIAlertController(title:"Câmera desativada",message:"Para ver o Toddy na sala, permita o acesso à câmera nos Ajustes.",preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"Continuar aqui",style:.cancel))
        alert.addAction(UIAlertAction(title:"Ajustes",style:.default){_ in
            if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}
        })
        present(alert,animated:true)
    }
    func garden(){
        ar?.session.pause()
        ar?.session.delegate=nil
        ar?.scene=SCNScene()
        ar?.removeFromSuperview()
        ar=nil
        if camera.parent==nil {scene.rootNode.addChildNode(camera)}
        display.scene=scene
        display.pointOfView=camera
        display.isHidden=false
        display.isPlaying=true
        stage.isHidden=false
        camera.isHidden=false
        mode.configuration?.title="Na minha sala"
        mode.configuration?.image=UIImage(systemName:"arkit")
        reposition()
        setNeedsStatusBarAppearanceUpdate()
    }
    func enterAR(){
        guard ar==nil else{return}
        let v=ARSCNView(frame:view.bounds)
        ar=v
        display.isHidden=true
        display.isPlaying=false
        display.scene=nil
        stage.isHidden=true
        camera.isHidden=true
        camera.removeFromParentNode()
        v.scene=scene
        v.session.delegate=self
        v.session.delegateQueue = .main
        v.automaticallyUpdatesLighting=false
        v.preferredFramesPerSecond=60
        v.antialiasingMode = .multisampling2X
        view.insertSubview(v,aboveSubview:display)
        gestures(v)
        mode.configuration?.title="Sem câmera"
        mode.configuration?.image=UIImage(systemName:"camera.fill")
        startTracking()
        setNeedsStatusBarAppearanceUpdate()
    }
    func startTracking(){
        let config=ARWorldTrackingConfiguration()
        config.planeDetection=[.horizontal]
        config.environmentTexturing = .none
        ar?.session.run(config,options:[.resetTracking,.removeExistingAnchors])
        reposition()
    }
    func session(_ session:ARSession,didFailWithError error:Error){
        guard ar?.session===session else{return}
        garden()
        info.text="A câmera foi interrompida. Tente abrir a sala de novo."
    }
    func sessionWasInterrupted(_ session:ARSession){
        if ar?.session===session {info.text="Câmera pausada."}
    }
    func sessionInterruptionEnded(_ session:ARSession){
        if ar?.session===session {startTracking()}
    }
    func reposition(){
        if !inAR && camera.parent==nil {scene.rootNode.addChildNode(camera);display.pointOfView=camera}
        stopGame()
        setSleep(false)
        floorID=nil
        placed = !inAR
        pet.root.isHidden = !placed
        pet.root.simdPosition = .zero
        turn = -0.86
        reticle.isHidden=placed
        toolbar.isHidden = !placed
        info.text = inAR ? "Mova o iPhone devagar e toque no chão livre." : "Deslize a mão sobre o Toddy para fazer carinho."
    }
    func hitFloor(_ p:CGPoint) -> (V,UUID)? {
        guard let v=ar, let frame=v.session.currentFrame,case .normal=frame.camera.trackingState,
              let q=v.raycastQuery(from:p,allowing:.existingPlaneGeometry,alignment:.horizontal) else{return nil}
        for r in v.session.raycast(q) {
            guard let anchor=r.anchor as? ARPlaneAnchor else{continue}
            let t=r.worldTransform.columns.3
            let point=V(t.x,t.y,t.z)
            if simd_distance(point,viewer)>4 || viewer.y-point.y<0.18 {continue}
            if let floorID,anchor.identifier != floorID {continue}
            return (point,anchor.identifier)
        }
        return nil
    }
    func touchesPet(_ point:CGPoint)->Bool {
        for hit in active.hitTest(point,options:[.searchMode:SCNHitTestSearchMode.all.rawValue]) {
            var node:SCNNode?=hit.node
            while let n=node {
                if n===pet.root {return true}
                node=n.parent
            }
        }
        return false
    }
    @objc func tapped(_ gesture:UITapGestureRecognizer){
        let p=gesture.location(in:active)
        if placed && touchesPet(p) {caress();return}
        if inAR {
            guard let (target,id)=hitFloor(p) else{
                info.text=placed ? "Toque no mesmo piso ou use o botão de reposicionar." : "Procure um piso iluminado e mova a câmera devagar."
                return
            }
            if !placed {
                floorID=id
                placed=true
                pet.root.simdPosition=target
                let d=viewer-target
                turn=atan2(d.x,d.z)-0.46
                pet.root.eulerAngles.y=turn
                pet.root.isHidden=false
                toolbar.isHidden=false
                reticle.isHidden=true
                info.text="Toque no Toddy ou em outro ponto do piso."
            } else {
                guard clearPath(to:target) else {info.text="Escolha um trecho mais curto e livre no piso.";return}
                stopGame();setSleep(false);destination=target
                info.text="Lá vai ele!"
            }
        } else {
            stopGame();setSleep(false)
            destination=V(Float(p.x/view.bounds.width-0.5)*0.21,0,0)
            info.text="Toque nele para fazer carinho."
        }
    }
    @objc func stroked(_ gesture:UIPanGestureRecognizer){
        guard placed else{return}
        let p=gesture.location(in:active)

        guard touchesPet(p) else{return}
        if clock>lovingUntil-1.2 {caress()}
        lovingUntil=clock+2

    }
    func clearPath(to target:V)->Bool {
        guard let v=ar else{return true}
        let start=pet.root.simdPosition
        let length=simd_distance(target,start)
        guard length<=2.5,abs(target.y-start.y)<0.08 else{return false}
        let count=max(1,Int(ceil(length/0.10)))
        for i in 1...count {
            let p=start+(target-start)*Float(i)/Float(count)
            let q=ARRaycastQuery(origin:p+V(0,0.55,0),direction:V(0,-1,0),allowing:.existingPlaneGeometry,alignment:.horizontal)
            guard let r=v.session.raycast(q).first,r.anchor?.identifier==floorID,
                  abs(r.worldTransform.columns.3.y-p.y)<0.08 else{return false}
        }
        return true
    }
    func stopGame(){
        ball.removeAllActions()
        ball.isHidden=true
        carrying=false
        runningForBall=false
        destination=nil
        home=nil
        lovingUntil=0
    }
    func setSleep(_ value:Bool){
        if value {stopGame()}
        asleep=value
        sleep.configuration?.title=value ? "Acordar":"Dormir"
        sleep.configuration?.image=UIImage(systemName:value ? "sun.max.fill":"moon.stars.fill")
        info.text=value ? "O Toddy está descansando." : "Toque no Toddy para fazer carinho."
    }
    func caress(){
        guard placed else{return}
        stopGame();setSleep(false)
        lovingUntil=clock+2.5
        UIImpactFeedbackGenerator(style:.soft).impactOccurred()
        info.text="Ele fechou os olhinhos."
        DispatchQueue.main.asyncAfter(deadline:.now()+2.7){[weak self] in
            guard let self, self.clock >= self.lovingUntil, self.info.text=="Ele fechou os olhinhos." else{return}
            self.info.text="Toque nele para fazer carinho."
        }
        let point=active.projectPoint(pet.head.worldPosition)
        heart.layer.removeAllAnimations()
        heart.frame=CGRect(x:CGFloat(point.x)-19,y:CGFloat(point.y)-56,width:38,height:35)
        heart.alpha=1
        UIView.animate(withDuration:1.4,delay:0,options:.curveEaseOut){
            self.heart.center.y -= 56
            self.heart.alpha=0
        }
    }
    func come(){
        guard placed else{return}
        stopGame();setSleep(false)
        let origin=pet.root.simdPosition
        let delta=viewer-origin
        let horizontal=V(delta.x,0,delta.z)
        let distance=simd_length(horizontal)
        if inAR && distance>0.85 {
            let target=origin+horizontal*(min(2,distance-0.78)/distance)
            if clearPath(to:target) {destination=target;info.text="Vem, Toddy!"}
            else {info.text="Toque em um ponto livre no mesmo piso."}
        }else{
            turn=atan2(delta.x,delta.z)
            info.text="Oi, Toddy!"
            if !inAR {destination=V(0,0,0.085)}
        }
    }
    func fetch(){
        guard placed else{return}
        stopGame();setSleep(false)
        let start=pet.root.simdPosition
        let delta=viewer-start
        let forward=simd_normalize(V(delta.x,0,delta.z)+V(0,0,0.00001))
        let right=V(forward.z,0,-forward.x)
        let candidates:[V]
        if inAR {
            let far:V=start-forward*Float(0.58)
            let side:V=right*Float(0.75)
            candidates=[far+side,far-side,start-forward*Float(0.82)]
        }else {
            let x:Float=start.x>0 ? -0.205:0.205
            candidates=[V(x,0,-0.19)]
        }
        guard let target=candidates.first(where:{clearPath(to:$0)}) else {
            info.text="Mostre mais espaço livre ao redor do Toddy."
            return
        }
        home=start
        runningForBall=true
        ball.isHidden=false
        let from=start+V(0,0.45,0)+forward*0.19
        ball.simdPosition=from
        let deltaBall:V=target+V(0,0.035,0)-from
        let toss=SCNAction.customAction(duration:0.60){node,elapsed in
            let t:Float=Float(elapsed)/0.60
            var location:V=from+deltaBall*t
            location.y += 0.9*t*(1-t)
            node.simdPosition=location
        }
        let up=SCNAction.moveBy(x:0,y:0.055,z:0,duration:0.12)
        let down=SCNAction.moveBy(x:0,y:-0.055,z:0,duration:0.12)
        ball.runAction(SCNAction.sequence([toss,up,down]))
        destination=target
        info.text="Vai buscar, Toddy!"
    }
    @objc func tick(_ timer:CADisplayLink){
        let dt=Float(min(0.05,max(0,timer.timestamp-previous)))
        previous=timer.timestamp
        clock+=dt
        guard placed else{
            if Int(clock*30)%5==0 {
                let ready=hitFloor(view.center) != nil
                reticle.tintColor=ready ? color(0x8FFFC1):.white
                if ready {info.text="Toque no chão para colocar o Toddy."}
            }
            return
        }
        var walking=false
        if let target=destination {
            let diff=target-pet.root.simdPosition
            let distance=simd_length(diff)
            let speed:Float=inAR ? 0.64:0.23
            if distance>0.008 {
                let direction=atan2(diff.x,diff.z)
                let error=atan2(sin(direction-turn),cos(direction-turn))
                turn+=error*min(1,dt*9)
                if abs(error)<0.75 {
                    pet.root.simdPosition+=diff*(min(distance,dt*speed)/distance)
                    walking=true
                }
            }else if runningForBall && !carrying {
                carrying=true
                ball.removeAllActions()
                destination=home
                info.text="Ele pegou a bolinha!"
            }else{
                destination=nil
                if carrying {stopGame();info.text="Muito bem, Toddy!"}
                else {info.text="Toque no Toddy para fazer carinho."}
                let v=viewer-pet.root.simdPosition
                turn=atan2(v.x,v.z)-0.56
            }
        }
        if !inAR {
            let focus:V = pet.root.simdPosition*Float(0.8)
            let aim:V = focus+V(-0.053,0.24,0)
            camera.simdLook(at:aim)
        }
        pet.root.eulerAngles.y=turn
        let d=viewer-pet.root.simdPosition
        let yaw=atan2(d.x,d.z)-turn
        let look=max(-0.78,min(0.78,atan2(sin(yaw),cos(yaw))))
        let pitch=max(-0.14,min(0.44,atan2(d.y-0.38,hypot(d.x,d.z))))
        pet.pose(time:clock,dt:dt,walking:walking,sleeping:asleep,petting:clock<lovingUntil,
                 look:destination==nil ? look:0,pitch:destination==nil ? pitch:0)
        if carrying { ball.simdPosition=pet.mouth.simdWorldPosition }
    }
}

final class Gallery:UIViewController {
    let images:[UIImage]
    let pages=UIScrollView()
    let dots=UIPageControl()
    init(images:[UIImage]){
        self.images=images
        super.init(nibName:nil,bundle:nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder:NSCoder){fatalError()}
    lazy var close=control("Voltar",icon:"chevron.left"){[weak self] in self?.dismiss(animated:true)}
    override func viewDidLoad(){
        super.viewDidLoad()
        view.backgroundColor=color(0x18231F)
        pages.isPagingEnabled=true
        pages.showsHorizontalScrollIndicator=false
        pages.delegate=self
        view.addSubview(pages)
        for photo in images {
            let image=UIImageView(image:photo)
            image.contentMode = .scaleAspectFit
            pages.addSubview(image)
        }
        dots.numberOfPages=images.count
        dots.addAction(UIAction{[weak self] _ in
            guard let self else{return}
            self.pages.setContentOffset(CGPoint(x:CGFloat(self.dots.currentPage)*self.pages.bounds.width,y:0),animated:true)
        },for:.valueChanged)
        view.addSubview(dots)
        view.addSubview(close)
    }
    override func viewDidLayoutSubviews(){
        super.viewDidLayoutSubviews()
        let w=view.bounds.width,h=view.bounds.height
        pages.frame=view.bounds
        pages.contentInsetAdjustmentBehavior = .never
        pages.contentSize=CGSize(width:w*CGFloat(images.count),height:h)
        for (i,v) in pages.subviews.compactMap({$0 as? UIImageView}).prefix(images.count).enumerated(){
            v.frame=CGRect(x:CGFloat(i)*w,y:0,width:w,height:h)
        }
        close.frame=CGRect(x:18,y:view.safeAreaInsets.top+14,width:114,height:48)
        dots.frame=CGRect(x:0,y:h-view.safeAreaInsets.bottom-68,width:w,height:40)
    }
}
extension Gallery:UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView:UIScrollView){
        if pages.bounds.width>0 {dots.currentPage=Int((pages.contentOffset.x/pages.bounds.width).rounded())}
    }
}
