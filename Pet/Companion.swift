import UIKit
import SceneKit
import simd

typealias V = SIMD3<Float>
func color(_ hex: Int, _ alpha: CGFloat = 1) -> UIColor {
    UIColor(red: CGFloat(hex >> 16)/255, green: CGFloat((hex >> 8)&255)/255,
            blue: CGFloat(hex&255)/255, alpha: alpha)
}
func coat(_ tint: UIColor) -> SCNMaterial {
    let m = SCNMaterial()
    m.diffuse.contents = tint
    m.lightingModel = .lambert
    m.isDoubleSided = true
    return m
}
extension SCNNode {
    @discardableResult func part(_ position: V = .zero, _ shape: SCNGeometry? = nil, _ tint: Int? = nil) -> SCNNode {
        let n = SCNNode()
        n.simdPosition = position
        n.geometry = shape
        if let tint { shape?.materials = [coat(color(tint))] }
        addChildNode(n)
        return n
    }
    @discardableResult func oval(_ p: V, _ radius: V, _ tint: Int) -> SCNNode {
        let sphere = SCNSphere(radius: 1)
        sphere.segmentCount = 32
        let n = part(p, sphere, tint)
        n.simdScale = radius
        return n
    }
    func softShadow(width: CGFloat, depth: CGFloat) -> SCNNode {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 128,height: 128)).image { context in
            let stops = [UIColor.black.withAlphaComponent(0.31).cgColor,UIColor.black.withAlphaComponent(0).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops,locations: nil)!
            let center = CGPoint(x:64,y:64)
            context.cgContext.drawRadialGradient(gradient, startCenter:center,startRadius:0,endCenter:center,endRadius:64,options:[])
        }
        let plane = SCNPlane(width:width,height:depth)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = image
        material.writesToDepthBuffer = false
        plane.materials = [material]
        let node = part(V(0,0.006,0),plane)
        node.eulerAngles.x = -.pi/2
        return node
    }
}

// Each section defines an ellipse along the local axis of the animal.
struct Section {
    var z: Float, y: Float, rx: Float, ry: Float
    init(_ z:Float,_ y:Float,_ rx:Float,_ ry:Float) {
        self.z=z; self.y=y; self.rx=rx; self.ry=ry
    }
}
func surface(_ sections:[Section], palette:[Int], shade:(V)->Int) -> SCNGeometry {
    var vertices:[SCNVector3] = []
    var normals:[SCNVector3] = []
    var faces = Array(repeating:[Int32](),count:palette.count)
    let count = 144
    var rows:[V] = []
    for k in 0..<(sections.count-1) {
        let a=sections[k], b=sections[k+1]
        let steps = max(2,Int((b.z-a.z)*43))
        for j in 0...steps where j<steps || k==sections.count-2 {
            let t=Float(j)/Float(steps)
            for i in 0..<count {
                let angle=Float(i)*2*Float.pi/Float(count)
                rows.append(V((a.rx+(b.rx-a.rx)*t)*cos(angle),
                              a.y+(b.y-a.y)*t+(a.ry+(b.ry-a.ry)*t)*sin(angle),
                              a.z+(b.z-a.z)*t))
            }
        }
    }
    for i in rows.indices {
        let row = i/count*count
        let next = row+(i+1)%count
        let previous = row+(i+count-1)%count
        let along = rows[min(i+count,rows.count-count+i%count)]-rows[max(i-count,i%count)]
        let normal = simd_normalize(simd_cross(rows[next]-rows[previous],along))
        vertices.append(SCNVector3(rows[i]))
        normals.append(SCNVector3(normal))
        if i+count < rows.count {
            let index=shade((rows[i]+rows[next+count])/2)
            faces[index].append(contentsOf:[i,next,i+count,next,next+count,i+count].map{Int32($0)})
        }
    }
    let used=faces.indices.filter{!faces[$0].isEmpty}
    let elements=used.map{SCNGeometryElement(indices:faces[$0],primitiveType:.triangles)}
    let geo=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals)], elements:elements)
    geo.materials=used.map{coat(color(palette[$0]))}
    return geo
}

final class Companion {
    let root=SCNNode()
    let body=SCNNode(), head=SCNNode(), tail=SCNNode()
    let mouth=SCNNode()
    let neck=SCNNode()
    var eyes:[SCNNode]=[], lids:[SCNNode]=[], ears:[SCNNode]=[], legs:[SCNNode]=[]
    private let white=0xF5F1E8, brown=0x664D40, tan=0xAC7852, dark=0x382526
    private var rest:Float=0
    private var love:Float=0
    private var stride:Float=0
    init() {
        root.simdScale=V(repeating:0.10)
        _ = root.softShadow(width:3.6,depth:6.4)
        root.addChildNode(body)
        let trunk:[Section]=[
            .init(-2.05,2.34,0.02,0.02),.init(-1.92,2.36,0.48,0.58),.init(-1.60,2.35,0.76,0.82),
            .init(-1.22,2.34,0.85,0.87),.init(-0.65,2.36,0.84,0.82),.init(0,2.32,0.89,0.91),
            .init(0.65,2.27,0.96,1.04),.init(1.16,2.29,0.91,1.07),.init(1.55,2.36,0.76,0.94),
            .init(1.85,2.46,0.44,0.60),.init(1.98,2.47,0.01,0.01)]
        let fur = surface(trunk,palette:[white,brown]) { p in
            let side = (p.z+1.12)*(p.z+1.12)*4.4 + (p.y-2.33)*(p.y-2.33)*1.94
            let saddle = p.z > 0.05+0.17*sin(3*p.y) && p.z < 1.11+0.22*(2.8-p.y) && p.y>1.55+0.2*p.z
            return (side<1 || saddle || (p.z < -1.61 && p.y>2.27)) ? 1:0
        }
        body.part(.zero,fur)
        body.addChildNode(neck)
        neck.oval(.zero,V(0.69,1.02,0.73),white)
        neck.eulerAngles.x=0.46
        body.addChildNode(tail)
        tail.simdPosition=V(0,2.82,-1.73)
        tail.oval(V(0,0.1,-0.42),V(0.13,0.14,0.53),brown).eulerAngles.x=0.28
        tail.oval(V(0,0.24,-0.86),V(0.092,0.10,0.24),white).eulerAngles.x=0.42
        for z:Float in [1.13,-1.32] {
            for side:Float in [-1,1] {
                let leg=body.part(V(0.52*side,2.24,z))
                legs.append(leg)
                let front=z>0
                leg.oval(V(0,-0.39,0),V(front ? 0.28:0.34,0.79,front ? 0.35:0.49),front ? white:0x705344)
                leg.oval(V(0,-0.94,0),V(0.225,0.60,0.24),white)
                leg.oval(V(0,-1.46,0),V(0.171,0.65,0.17),white)
                leg.oval(V(0,-2.04,0.10),V(0.22,0.195,0.325),white)
                for toe:Float in [-1,0,1] {
                    leg.oval(V(toe*0.12,-2.09,0.29),V(0.092,0.136,0.14),0xF9F1E1)
                }
            }
        }
        body.addChildNode(head)
        let skull:[Section]=[
            .init(-0.86,0,0.02,0.02),.init(-0.77,0.06,0.46,0.50),.init(-0.50,0.08,0.77,0.76),
            .init(-0.16,0.09,0.90,0.86),.init(0.13,0.08,0.90,0.85),.init(0.39,0.04,0.82,0.74),
            .init(0.63,-0.06,0.66,0.57),.init(0.78,-0.16,0.49,0.41),.init(1.08,-0.23,0.39,0.30),
            .init(1.33,-0.27,0.335,0.25),.init(1.46,-0.27,0.24,0.17),.init(1.51,-0.26,0.02,0.02)]
        head.part(.zero,surface(skull,palette:[0x916D59,0xA97B59,0xC2A18A,0xEAD3BE]){ p in
            if p.y < -0.48 && p.z>0.48 { return 3 }
            if p.z>1.02+0.13*sin(10*p.x)+0.32*(p.y+0.25) && p.y < -0.14 {return 2}
            if p.z>0.26 && abs(p.x)>0.18 && p.y<0.39 {return 1}
            return 0
        })
        for side:Float in [-1,1] {
            let ear=head.part(V(0.70*side,0.45,-0.10))
            ears.append(ear)
            ear.oval(V(0.08*side,0.015,0.01),V(0.30,0.25,0.34),0x744632)
            let flap=surface([
                .init(-0.30,0,0.02,0.02),.init(-0.18,0.035,0.23,0.10),
                .init(0,0.058,0.344,0.14),.init(0.28,0.04,0.346,0.12),
                .init(0.59,-0.02,0.199,0.085),.init(0.86,-0.105,0.066,0.043),
                .init(0.90,-0.12,0.012,0.012)],palette:[0x744833,0x92654A]){$0.y < -0.06 ? 0:1}
            let fold=ear.part(V(0.156*side,0.112,0.025),flap)
            let down=simd_normalize(V(0.37*side,-0.83,0.45))
            let across=simd_normalize(simd_cross(V(0.70*side,0.12,0.78),down))
            let outward=simd_cross(down,across)
            fold.simdOrientation=simd_quatf(simd_float3x3(columns:(across,outward,down)))
            let socket=head.part(V(0.452*side,0.065,0.634))
            socket.eulerAngles.y=side*0.43
            let eye=socket.part()
            eyes.append(eye)
            eye.oval(.zero,V(0.201,0.161,0.106),0x352222)
            eye.oval(V(-side*0.018,0,0.05),V(0.146,0.143,0.082),0x643F2B)
            eye.oval(V(-side*0.024,0.014,0.089),V(0.104,0.116,0.06),0x1D1617)
            eye.oval(V(-0.052,0.075,0.14),V(repeating:0.038),0xFFFFFF)
            eye.oval(V(0.04,-0.045,0.143),V(repeating:0.015),0xFFEBCB)
            lids.append(socket.oval(V(0,-0.014,0.084),V(0.174,0.021,0.026),dark))
            socket.oval(V(0,0.222,0.03),V(0.172,0.069,0.057),0xCD9662).eulerAngles.z = -side*0.22
            for i in 0..<3 {
                head.oval(V(side*(0.30-Float(i)*0.045),-0.33+Float(i%2)*0.05,1.31+Float(i)*0.047),V(repeating:0.022),0x896353)
            }
        }
        head.oval(V(0,-0.223,1.445),V(0.264,0.172,0.157),0x563736)
        for side:Float in [-1,1] {
            head.oval(V(side*0.126,-0.228,1.58),V(0.067,0.046,0.024),0x28191B)
        }
        head.oval(V(-0.045,-0.12,1.555),V(0.078,0.021,0.023),0xAC8478)
        head.oval(V(0,-0.463,1.15),V(0.295,0.041,0.30),dark)
        head.oval(V(0,-0.523,1.065),V(0.30,0.085,0.35),0xE9D6BC)
        head.addChildNode(mouth)
        mouth.simdPosition=V(0,-0.53,1.56)
        pose(time:0,dt:1,walking:false,sleeping:false,petting:false,look:0,pitch:0)
    }
    func pose(time:Float,dt:Float,walking:Bool,sleeping:Bool,petting:Bool,look:Float,pitch:Float) {
        rest += ((sleeping ? 1:0)-rest)*min(1,dt*4)
        love += ((petting ? 1:0)-love)*min(1,dt*5)
        let wave=sin(time*2.4)
        if walking {stride += dt*12}
        let bounce:Float = walking ? 0.115*abs(sin(stride)):0
        body.simdPosition.y = -1.18*rest+bounce
        let breath=0.021*wave
        let tuck=rest*1.44
        for (i,leg) in legs.enumerated() {
            let step:Float = walking ? (i==0 || i==3 ? 0.36:-0.36)*sin(stride):0
            leg.eulerAngles.x = step + (i<2 ? -tuck:tuck)
            leg.simdPosition.y = 2.24-0.56*rest
            leg.simdScale.z=1-0.30*rest
        }
        neck.simdPosition=V(0,3.03-0.78*rest,1.51+0.20*rest)
        neck.simdScale.y=1-0.38*rest
        head.simdPosition=V(0,3.82+breath-1.38*rest,1.94+rest*0.43)
        head.eulerAngles.x = -pitch*(1-rest)-0.29*love+0.135*rest+0.025*wave
        head.eulerAngles.y=look*(1-rest)*(0.68-0.16*love)+0.06*sin(time*1.6)+0.52*rest
        head.eulerAngles.z=0.06*sin(time*1.75)+0.13*love-0.06*rest
        let blink=max(0,1-abs(time.truncatingRemainder(dividingBy:4.6)-2.6)*10)
        let open=max(0.02,1-max(blink,max(love,rest)))
        for i in eyes.indices {
            eyes[i].simdScale.y=open
            eyes[i].isHidden=open<0.22
            lids[i].isHidden=open>0.22
            ears[i].eulerAngles.x=0.09*wave+(walking ? 0.17*sin(stride*2):0)-love*0.22
        }
        tail.eulerAngles.y=sin(time*(petting || walking ? 14:5))*(0.36+love*0.66)*(1-rest)
    }
}
