#include <metal_stdlib>
using namespace metal;

// Local axes: X across the chest, Y up, Z towards the nose. All limb
// endpoints and the camera share the same clock for a seamless gait.
constant float tau = 6.28318530718f;
enum Action { Stand, Walk, Run, Sniff, Left, Right, Both, Yarn, Roll,
              Sleep, Stretch, Meow, Dizzy, Sit, Purr, Lie,
              Creep, Trot, Sprint, Brake, Pivot, Groom, Loading, Wake };

float2 rot(float2 p,float a) {
    float c=cos(a), s=sin(a);
    return float2(c*p.x-s*p.y,s*p.x+c*p.y);
}
float sq(float a) { return a*a; }
float blend(float a,float b,float k) {
    float h=max(k-abs(a-b),0.f)/k;
    return min(a,b)-h*h*k*.25f;
}
float ell(float3 p,float3 r) {
    float3 w=p/r;
    return (length(w)-1.f)*min(r.x,min(r.y,r.z));
}
float cap(float3 p,float3 a,float3 b,float r,float e) {
    float3 u=b-a;
    float k=saturate(dot(p-a,u)/(dot(u,u)+.00001f));
    return length(p-a-k*u)-mix(r,e,k);
}
struct Cat {
    int pose;
    float lap, pull, earRub, push;
    float4 affect; // slow blink, cheek rub, tension, surprise
    float arch, phase, yaw, blink, voice, lean, tilt, turn, topple, bow;
    float earFold, earFlick, tailSwing, tumble, rollY, spiral, drowsy, quality;
    float3 head, shoulder, hip, foot[4], knee[4], hock[4], wrist[4], tail[7];
    int accessory; // 0 none, 1 Santa hat
    float3 hatBend, hatTip;
};

// Solve a pair of segments in the plane of the limb. The foreleg folds
// backwards at the elbow, the hind leg forwards at the stifle. Allow a
// little reach past the natural span without snapping to a straight line.
inline float3 gaitJoint(float3 root, float3 end, float side, bool fore, float fold) {
    float3 d=end-root;
    float lengthD=max(length(d),.0001f);
    d/=lengthD;
    float3 bend=cross(float3(1,0,0),d)*(fore?1.f:-1.f);
    bend+=float3(side*(.104f+.112f*fold),0,0);
    bend=normalize(bend-dot(bend,d)*d+float3(0,0,.0001f));
    float upper=fore?.365f:.344f, lower=fore?.348f:.313f;
    float along=clamp(.5f*(lengthD+(upper*upper-lower*lower)/lengthD),.30f*lengthD,.72f*lengthD);
    float height2=upper*upper-along*along;
    float height=sqrt(.0025f+.5f*(height2+sqrt(height2*height2+.00013f)));
    return root+along*d+height*bend;
}

// t is distance phase, with one cycle per 0.80 / 1.16 / 1.88 / 2.76 /
// 3.45 model units before strideScale. Positive bank leans into local +X.
inline void locomotion(thread Cat& c, int a, float t, float strideScale, float liftFactor, float bank) {
    bool creep=a==Creep, trot=a==Trot, dash=a==Sprint, bound=dash||a==Run;
    t=fract(t);
    float q=t*tau, q2=2.f*q;
    float stride=(creep?.80f:trot?1.88f:dash?3.45f:bound?2.76f:1.16f)*clamp(strideScale,.70f,1.32f);
    float duty=creep?.72f:trot?.42f:dash?.20f:bound?.27f:.62f;
    float impact=sin(q), extension=-cos(q);
    float flight=sq(cos(q));
    float clear=1.f-smoothstep(0.f,dash?.114f:.078f,.5f*abs(fract(2.f*t+.5f)-.5f));
    // Extension peaks between rear toe-off and forepaw contact; the other
    // aerial phase folds the back legs right under the chest.
    float extra=bound?clear*(.042f+.147f*saturate(liftFactor)):0.f;
    float sway=cos(q-1.92f), shift=cos(q-3.49f);
    c.turn=-.129f*sin(c.yaw)+.18f*bank;
    c.tilt=-.101f*bank;
    c.earFlick=.23f*sin(q-.72f)+.21f*sin(q2-1.2f);
    c.tailSwing=0.f;
    if (bound) {
        float jump=(dash?.249f:.177f)*flight+extra;
        float reach=extension*(dash?.183f:.132f);
        c.hip=float3(.025f*cos(q-.52f)-.032f*bank,.753f+jump-.123f*impact,-.393f-reach);
        c.shoulder=float3(.024f*cos(q+.17f)+.077f*bank,.767f+jump+.128f*impact,.318f+reach);
        c.head=float3(.03f*cos(q-.33f)+.138f*bank,(dash?1.067f:1.173f)+.65f*jump+.071f*impact-.054f*extension,
                      .676f+reach+(dash?.11f:.032f));
        c.arch=.043f-.142f*extension;
        c.bow=.013f+.092f*sin(q-.4f);
        c.tilt+=.038f*sin(q-.29f);
        c.earFold=(dash?.81f:.46f)+.14f*sin(q-.94f);
    } else if (trot) {
        float spring=.168f*sq(cos(q+.183f));
        c.hip=float3(.044f*sin(q)-.028f*bank,.765f+spring,-.427f+.041f*sin(q2-.76f));
        c.shoulder=float3(-.038f*sin(q)+.076f*bank,.81f+.155f*sq(cos(q+.33f)),.393f-.027f*sin(q2-.76f));
        c.head=float3(-.021f*sin(q-.25f)+.154f*bank,1.30f+.089f*sq(cos(q-.03f)),.643f-.041f*sin(q2-.84f));
        c.arch=.018f+.061f*sin(q2-.48f);
        c.tilt+=.056f*cos(q-.49f);
        c.bow=.072f+.067f*sin(q2+.12f);
        c.earFold=.208f+.119f*sin(q2-.55f);
    } else {
        // Each end of the spine carries its weight on a different beat.
        float load=cos(q2-.32f), shoulderLoad=cos(q2-2.77f);
        c.hip=float3(.063f*sway-.029f*bank,(creep?.698f:.80f)+.048f*load,-.448f+.017f*cos(q2-.62f));
        c.shoulder=float3(.058f*shift+.059f*bank,(creep?.625f:.834f)+.051f*shoulderLoad,.389f-.021f*cos(q2-.57f));
        c.head=float3(.028f*cos(q-3.92f)+.13f*bank,(creep?.951f:1.362f)+.027f*cos(q2-3.51f),
                      (creep?.77f:.61f)+.024f*sin(q2-1.44f));
        c.arch=(creep?-.014f:.026f)+.027f*cos(q2-.83f);
        c.tilt+=.041f*cos(q-3.71f);
        c.bow=(creep?-.083f:.071f)+.037f*sin(q2-2.71f);
        c.earFold=(creep?.248f:.102f)+.063f*sin(q2-2.97f);
        c.earFlick+=.24f*sin(3.f*q+.62f);
    }
    for(int i=0;i<4;i++) {
        bool front=i<2, left=(i&1)!=0;
        float side=left?1.f:-1.f;
        float start=(left?0.f:.5f)+(front?.25f:0.f);
        if(trot) start=(front==left?.5f:0.f)+(front?0.f:.027f);
        if(bound) start=(front?.75f:.25f)-.5f*duty+(front?.037f:-.032f)*side;
        float phase=fract(t-start);
        float u=saturate((phase-duty)/(1.f-duty));
        // During stance Z decreases by exactly the travelled distance.
        // Blending in one stride only in flight gives C1 lift-off and landing.
        float recovery=u*u*(3.f-2.f*u);
        float z=stride*(.5f*duty-phase+recovery);
        float swing=max(0.f,sin(M_PI_F*u));
        float arc=swing*(1.19f-.38f*u);
        float fold=swing*swing*(1.45f-.96f*u);
        float rise=(creep?.184f:trot?.322f:dash?.43f:bound?.363f:.265f)*arc;
        float pitch=-(front?.88f:1.06f)*fold+.205f*swing*smoothstep(.55f,.91f,u);
        float width=front?.213f:.243f;
        if(bound) {
            // Spread the hind pair outside the front pair when gathered.
            width+=(front?-.039f:.077f)*swing;
            float trail=smoothstep(0.f,.18f,u)*(1.f-smoothstep(.18f,.48f,u));
            float reach=smoothstep(.52f,.81f,u)*(1.f-smoothstep(.82f,1.f,u));
            float strength=dash?1.f:.57f;
            if(front) {
                z+=.233f*reach*strength;
                pitch+=.34f*reach;
                rise+=.12f*reach*strength;
            } else {
                z-=.163f*trail*strength;
                pitch-=1.71f*trail*strength;
                rise+=.11f*trail*strength;
            }
        } else width+=(creep?.019f:-.032f)*swing;
        float z0=front?(bound?.478f:.411f):(bound?-.474f:-.513f);
        float3 w=float3(side*width+.035f*bank*swing,.117f+rise+extra,z0+z);
        float toeLength=(front?.164f:.148f)+.042f*swing;
        float3 toe=w+float3(.012f*side,sin(pitch)*toeLength,cos(pitch)*toeLength);
        float3 root=(front?c.shoulder:c.hip)+float3(.198f*side,-.018f,0);
        float3 ankle=front?w:w+float3(.011f*side,.168f+.039f*fold,-.122f-.063f*fold);
        float3 knee=gaitJoint(root,ankle,side,front,fold);
        c.wrist[i]=w;
        c.foot[i]=toe;
        c.knee[i]=knee;
        c.hock[i]=front?mix(knee,w,.61f)+float3(0,.007f,-.017f*fold):ankle;
    }
    for(int i=0;i<7;i++) {
        float u=float(i)/6.f;
        float drift=sin(q-.58f-1.87f*u), flutter=sin(q2-.46f-1.04f*u);
        float look=pow(max(0.f,cos(c.yaw)),4.f);
        float sideways=-(creep?.343f:bound?.31f:.902f)*look-.368f*bank;
        float3 tail;
        if(bound) {
            float lift=dash?.136f:.445f;
            tail=float3(u*(.142f*drift+sideways),.044f+u*(lift+.137f*drift)+.083f*u*u*flutter,-.177f-.887f*u);
        } else if(creep) {
            tail=float3(u*(.287f*drift+sideways),.038f-.32f*u+.271f*sq(u*u)+.051f*flutter*u,-.183f-.933f*u);
        } else {
            float loft=(trot?.838f:1.083f)-.29f*look;
            tail=float3((sideways+.263f*drift)*sin(1.61f*u),.074f+loft*u+.111f*flutter*u,
                        -.203f-.901f*u+.522f*u*u*u+.091f*u*drift);
        }
        float3 p=c.hip+tail;
        p.xz*=min(1.f,1.693f/max(.01f,length(p.xz)));
        c.tail[i]=p;
    }
}

// Timelines are normalized to the length of the action, independent of FPS.
inline float hold(float a,float b,float d,float e,float t) {
    return smoothstep(a,b,t)*(1.f-smoothstep(d,e,t));
}
float3 facePoint(float3 h,thread const Cat& c);

// Each lick has its own downbeat. The head approaches first, then the
// tongue extends, draws back along the fur and disappears under the lip.
inline void lick(thread float &dip, thread float &lap, thread float &pull,
                 float seconds, float start, float length) {
    float u=(seconds-start)/length;
    dip+=hold(.0f,.35f,.46f,1.f,u);
    float strength=hold(.16f,.38f,.66f,.89f,u);
    lap+=strength;
    pull+=strength*smoothstep(.38f,.79f,u);
}

inline float3 tongueTip(float lap,float pull) {
    return float3(0,-.222f-.109f*lap+.018f*pull,.465f+.096f*lap-.065f*pull);
}

inline float earBend(float fold,float flick,float rub,float side) {
    return clamp(fold+.138f*flick*side+max(0.f,rub*side),-.21f,1.f);
}

// Lift outside the cheek, catch the ear and wipe down across the face.
// The paw moves in head space, so changing the head tilt keeps contact.
inline void washPaw(thread Cat &c,int i,float weight,float sweep,float dip,float low) {
    if(weight<=0.f) return;
    float side=i==0?-1.f:1.f;
    float up=hold(.0f,.415f,.47f,1.f,sweep);
    float outside=hold(.0f,.24f,.62f,.95f,sweep);
    float brush=smoothstep(.43f,.87f,sweep);
    float3 local=float3(0,-.451f-.121f*(1.f-dip),.524f);
    local=mix(local,float3(side*.493f,-.06f,.432f),outside);
    local=mix(local,float3(side*.465f,.571f,.139f),up*up);
    local=mix(local,float3(side*.241f,.046f,.566f),
              hold(.52f,.694f,.711f,.944f,sweep));
    float3 toe=facePoint(local,c);
    float3 axis=normalize(float3(-side*(.85f-.54f*up),.11f+1.08f*up,.69f-.37f*up));
    float3 wrist=toe-.189f*axis;
    // Roll the elbow away from the cheek on the way up. Keep the lower
    // arm across the chest on the downstroke, as the wrist turns inward.
    float3 elbow=float3(side*(.342f+.142f*outside),.47f-.197f*low+.337f*up,
                        .579f+.107f*outside+.097f*brush*outside);
    c.knee[i]=mix(c.knee[i],elbow,weight);
    c.hock[i]=mix(c.hock[i],mix(elbow,wrist,.58f)+float3(0,-.029f,.046f),weight);
    c.wrist[i]=mix(c.wrist[i],wrist,weight);
    c.foot[i]=mix(c.foot[i],toe,weight);
}

inline void grooming(thread Cat &c,float t) {
    float s=t*9.6f; // Pose.groom.clip.seconds
    float low=hold(.04f,.54f,1.19f,1.72f,s);
    float right=hold(.095f,.51f,3.68f,4.02f,s);
    float left=hold(4.025f,4.37f,5.51f,5.94f,s);
    float first=saturate((s-2.69f)/.87f), second=saturate((s-4.91f)/.745f);
    float sweep=s<4.f?first:second;
    float ear=hold(.17f,.4f,.47f,.9f,sweep);
    float press=hold(.255f,.377f,.475f,.674f,sweep);
    float side=right-left, wash=right+left;
    float dip=0,lap=0,pull=0;
    lick(dip,lap,pull,s,.49f,.354f);
    lick(dip,lap,pull,s,.851f,.383f);
    lick(dip,lap,pull,s,1.61f,.365f);
    lick(dip,lap,pull,s,1.986f,.331f);
    lick(dip,lap,pull,s,2.335f,.35f);
    lick(dip,lap,pull,s,4.287f,.31f);
    lick(dip,lap,pull,s,4.6f,.30f);

    // Weight settles over the supporting foot before the other lifts.
    float counter=hold(.024f,.33f,3.71f,4.02f,s)-hold(3.982f,4.29f,5.48f,5.91f,s);
    c.hip.x+=.041f*counter;
    c.shoulder+=float3(.096f*counter,-.079f*wash-.26f*low-.036f*dip,.037f*wash);
    c.arch+=.068f*low;
    float bow=.043f-.228f*wash-.141f*low-.105f*dip-.068f*ear;
    c.bow=mix(c.bow,bow,hold(.02f,.34f,5.56f,5.98f,s));
    c.tilt=side*(.09f+.515f*ear-.146f*hold(.56f,.74f,.81f,1.f,sweep));
    c.turn=side*(.484f-.665f*low-.29f*ear+.195f*left);
    c.head=mix(c.head,float3(.034f*side-.156f*side*ear,1.294f-.335f*low-.107f*dip-.094f*ear,
                             .488f+.045f*low+.063f*dip),wash);
    c.earRub=-.686f*press*side;
    c.earFlick=side*hold(.62f,.69f,.732f,.9f,sweep);
    c.blink=max(hold(.244f,.495f,3.632f,3.933f,s),hold(4.18f,4.39f,5.56f,5.86f,s));
    c.lap=lap; c.pull=pull;
    washPaw(c,0,right,first,dip,low);
    washPaw(c,1,left,second,dip,0.f);

    // Slide the forelegs out, roll the pelvis onto one haunch and bend
    // back toward the near flank. The last two strokes reach farther aft.
    float down=hold(5.735f,6.456f,8.645f,9.544f,s);
    float twist=hold(5.975f,6.547f,8.39f,9.08f,s);
    float rear=hold(7.354f,7.782f,8.42f,8.91f,s);
    float nod=0,coat=0,drag=0;
    lick(nod,coat,drag,s,6.422f,.471f);
    lick(nod,coat,drag,s,6.935f,.447f);
    lick(nod,coat,drag,s,7.578f,.452f);
    lick(nod,coat,drag,s,8.087f,.426f);
    c.lap+=coat; c.pull+=drag;
    // Keep the muzzle in profile for either resting angle as she curls up.
    float frontal=1.f-smoothstep(.22f,.76f,abs(c.yaw));
    c.yaw+=(1.041f+(.21f-c.yaw)*frontal)*down;
    c.hip=mix(c.hip,float3(.052f,.428f,-.417f),down);
    c.shoulder=mix(c.shoulder,float3(.021f,.395f+.021f*nod,.364f),down);
    c.head=mix(c.head,float3(-.085f,.866f,.687f),down);
    c.head=mix(c.head,float3(-.189f-.069f*rear,1.155f-.132f*nod+.063f*rear,
                             .444f-.243f*rear-.042f*nod),twist);
    c.turn=mix(c.turn,-2.448f-.21f*rear+.084f*nod,twist);
    c.tilt+=twist*(-.228f-.138f*nod);
    c.bow-=.243f*twist+.197f*nod;
    c.blink=max(c.blink,hold(6.265f,6.518f,8.492f,8.741f,s));
    c.earFold+=.101f*down;
    c.earFlick+=.95f*hold(8.67f,8.77f,8.805f,8.95f,s)-.34f*hold(8.85f,8.94f,8.98f,9.14f,s);
    for(int i=0;i<4;i++) {
        bool fore=i<2;
        float signX=(i&1)?1.f:-1.f;
        float amount=fore?hold(5.788f,6.407f,8.852f,9.541f,s-(i==1?.056f:0.f)):down;
        float3 w=float3(signX*(fore?.209f:.286f),.114f,fore?.871f+.078f*signX:-.012f);
        float3 knee=fore?float3(signX*.232f,.177f,.501f):
                    float3(signX*.318f,.381f,-.217f);
        float3 hock=fore?mix(knee,w,.53f):float3(signX*.333f,.166f,-.336f);
        c.knee[i]=mix(c.knee[i],knee,amount);
        c.hock[i]=mix(c.hock[i],hock,amount);
        c.wrist[i]=mix(c.wrist[i],w,amount);
        c.foot[i]=mix(c.foot[i],w+float3(signX*.043f,0,.189f),amount);
    }
    for(int j=0;j<7;j++) {
        float u=float(j)/6.f;
        float3 p=float3(-.296f*sin(u*3.f),.143f+.23f*sq(1.f-u),-.574f-.924f*u);
        p.x+=.181f*u*u*sin(4.f*s-2.f*u);
        float still=hold(.0f,.623f,8.934f,9.6f,s);
        float flick=hold(3.37f,3.85f,4.04f,4.73f,s);
        float3 lowTail=float3(-.065f-1.255f*sin(u*1.57f),
                              .123f+.258f*sq(1.f-u)+.121f*flick*sq(u),
                              -.503f-.288f*sin(3.7f*u)+.14f*flick*sq(u));
        c.tail[j]=mix(mix(c.tail[j],lowTail,still),p,down);
    }
}

Cat animate(int a,float t,float yaw,float stride,float lift,float bank,float confusion,float spin,float turning) {
    Cat c={};
    float q=t*tau, breath=.5f-.5f*cos(q), bob=sin(q);
    c.phase=q; c.pose=a; c.yaw=yaw; c.rollY=.825f;
    if(a==Walk||a==Run||a==Creep||a==Trot||a==Sprint) {
        locomotion(c,a,t,stride,lift,bank);
        return c;
    }
    bool swat=a==Left||a==Right||a==Both, both=a==Both;
    bool quiet=a==Stand||a==Sit||a==Loading;
    float signPaw=a==Left?-1.f:a==Right?1.f:0.f;
    float back=swat?hold(0.f,.212f,.224f,.392f,t):0;
    float slam=swat?hold(.236f,.384f,.458f,.897f,t):0;
    float snap=swat?hold(.352f,.426f,.441f,.67f,t):0;
    float tap=swat?hold(.23f,.396f,.53f,.948f,t):0;
    float hop=both?.249f*hold(.071f,.226f,.232f,.398f,t):0.f;
    float sit=a==Lie?smoothstep(.012f,.268f,t):(a==Sleep||a==Sit||a==Loading||a==Groom?1.f:0.f);
    float rest=a==Sleep?1.f:a==Lie?smoothstep(.311f,.829f,t):a==Wake?1.f-smoothstep(.234f,.48f,t):0.f;
    float rise=a==Wake?hold(.078f,.262f,.286f,.461f,t):0.f;
    float bow=a==Stretch?1.f:a==Wake?hold(.25f,.461f,.578f,.828f,t):0.f;
    float extend=a==Stretch?.5f+.5f*sin(q-1.5f):a==Wake?hold(.27f,.43f,.588f,.779f,t):0.f;
    float shake=a==Wake?hold(.75f,.825f,.896f,.999f,t)*sin(q*9.f):0.f;
    float nose=a==Sniff?hold(0.f,.27f,.74f,1.f,t):0.f;
    float tuck=a==Brake||a==Pivot?hold(0.f,.28f,.366f,.97f,t):0.f;
    float plant=a==Brake||a==Pivot?hold(0.f,.19f,.55f,.99f,t):0.f;
    float turn=a==Pivot?bob*plant:0.f;
    float joy=a==Purr?hold(.01f,.122f,.86f,.992f,t):0.f;
    float whirl=a==Dizzy?hold(0.f,.065f,.36f,.493f,t):0.f;
    float fall=a==Dizzy?hold(.396f,.557f,.795f,.957f,t):0.f;
    float flop=a==Dizzy?hold(.415f,.52f,.786f,.926f,t):0.f;
    float curl=a==Roll?hold(0.f,.191f,.814f,1.f,t):0.f;
    float steps=whirl+joy;
    float kick=sin(q*(a==Dizzy?9.f:6.f));
    float bobble=.047f*abs(kick)*steps;
    c.voice=a==Meow?hold(.053f,.216f,.601f,.899f,t)*(.91f-.09f*cos(q*2.57f)):0.f;
    c.blink=quiet?hold(.646f,.681f,.692f,.731f,t):max(joy,max(c.voice*1.7f,max(curl,snap)));
    if(a==Lie) c.blink=smoothstep(.678f,.831f,t);
    if(a==Sleep) c.blink=1;
    if(a==Stretch) c.blink=hold(.237f,.403f,.66f,.826f,t);
    if(a==Wake) c.blink=1.f-smoothstep(.045f,.149f,t)+hold(.373f,.47f,.611f,.71f,t)+hold(.791f,.822f,.867f,.93f,t);
    c.blink=saturate(c.blink);
    c.drowsy=rest;
    c.earFold=.112f*rest+.356f*snap+.132f*bow+.64f*curl+.282f*flop+.208f*whirl;
    c.earFlick=(quiet||a==Sleep?hold(.21f,.235f,.241f,.293f,t)-hold(.298f,.327f,.337f,.368f,t)*.57f:0.f)+.66f*shake+.38f*whirl*kick;
    c.turn=quiet?.209f*sin(q-.18f)+.051f*sin(2*q):.046f*bob;
    c.tilt=quiet?.043f+.089f*sin(q+.14f):.024f*bob;
    c.arch=.025f*breath+.095f*tuck-.131f*bow+.167f*curl;
    c.hip=float3(-.17f*turn,.81f+hop-.018f*breath-.393f*sit+bobble,-.47f+.186f*sit);
    c.shoulder=float3(.124f*turn,.836f+hop+.032f*breath+.038f*sit-.186f*nose+bobble,.366f-.132f*sit);
    c.head=c.shoulder+float3(.05f*turn+.023f*bob,.532f+.025f*breath+.129f*c.voice-.522f*nose,.212f+.24f*nose-.13f*c.voice);
    c.bow=.12f-.432f*nose+.364f*c.voice+.028f*sin(q+.45f);
    if (a==Sniff||a==Yarn) {
        c.head+=a==Yarn?float3(.102f*bob,-.28f+.051f*sin(2*q),.14f):float3(.14f*nose*bob,.037f*sin(5*q)*nose,.04f*nose);
        if(a==Yarn) c.bow=-.184f;
    }
    if (swat) {
        c.hip+=float3(-signPaw*.061f*back,-.149f*back+.043f*slam,-.137f*back+.069f*slam);
        c.shoulder+=float3(-signPaw*.116f*back+signPaw*.097f*slam,.083f*back-.30f*slam-.093f*snap,-.184f*back+.334f*slam);
        c.head+=float3(-signPaw*.213f*back+signPaw*.12f*slam,.106f*back-.394f*slam-.115f*snap,-.202f*back+.317f*slam);
        c.tilt+=signPaw*(.27f*back-.199f*slam);
        c.turn+=signPaw*(.115f*back-.088f*slam);
        c.bow+=.11f*back-.278f*slam+.116f*snap;
        c.arch+=.085f*slam;
    } else if(a==Brake||a==Pivot) {
        bool brake=a==Brake;
        c.hip+=float3(0,(brake?.124f:-.175f)*tuck,brake?-.134f*tuck:.081f*plant);
        c.shoulder+=float3(0,(brake?-.345f:-.249f)*tuck,brake?-.152f*tuck:-.043f*tuck);
        c.head+=float3(0,(brake?-.441f:-.292f)*tuck,.231f*tuck-.128f*plant);
        c.tilt-=.388f*turn;
        c.turn-=brake?0.f:.313f*plant;
        c.bow+=.202f*tuck;
        c.blink=brake?smoothstep(.931f,1.f,tuck):0.f;
    } else if(a==Purr) {
        c.yaw+=tau*smoothstep(.168f,.823f,t);
        c.turn=.242f*joy*sin(3*q); c.tilt=.161f*joy*sin(4*q+.41f);
        c.head+=float3(.023f*sin(22*q),.1f+.045f*sin(19*q),-.046f)*joy;
        c.bow+=.213f*joy;
    } else if(a==Dizzy) {
        // Look ahead of the paws, lose balance, land on the back and kick.
        c.yaw+=spin*tau*smoothstep(.015f,.417f,t);
        c.turn=spin*whirl*(.281f+.183f*sin(q*4.f))+.21f*flop*kick;
        c.tilt=.351f*whirl*sin(q*4.5f)+.165f*flop*sin(q*5);
        c.topple=spin*(M_PI_F*fall+.167f*flop*sin(5*q)+.172f*whirl*sin(4*q));
        c.rollY=.755f-.074f*flop;
        c.spiral=hold(.25f,.376f,.793f,.917f,t);
        c.hip=mix(c.hip,float3(.032f*kick,.92f,-.395f),flop);
        c.shoulder=mix(c.shoulder,float3(-.064f*kick,.901f,.188f),flop);
        c.head=mix(c.head,float3(.114f*sin(4*q),.79f-.032f*kick,.732f),flop);
        c.bow-=1.02f*flop;
    } else if(a==Roll) {
        c.rollY=.864f+.047f*sq(sin(2*q));
        c.tumble=tau*smoothstep(.075f,.928f,t);
        c.hip=mix(c.hip,float3(0,1.05f,-.372f),curl);
        c.shoulder=mix(c.shoulder,float3(0,1.27f,.154f),curl);
        c.head=mix(c.head,float3(0,.78f,.425f),curl);
        c.bow-=1.47f*curl;
    }
    c.hip=mix(c.hip,float3(0,.986f+.064f*extend,-.548f),bow);
    c.shoulder=mix(c.shoulder,float3(0,.407f+.089f*(1.f-extend),.306f),bow);
    c.head=mix(c.head,float3(.048f*bob,.698f-.103f*extend,.814f+.063f*extend),bow);
    c.bow+=.093f*bow+.094f*shake;
    c.hip=mix(c.hip,float3(-.175f,.419f+.018f*breath,-.312f),rest);
    c.shoulder=mix(c.shoulder,float3(-.159f,.371f+.029f*breath+.11f*rise,.144f),rest);
    c.head=mix(c.head,float3(.176f,.565f+.021f*breath+.375f*rise,.552f),rest);
    c.turn+=(-.568f+.316f*rise)*rest+.26f*shake;
    c.tilt+=(.241f-.132f*rise)*rest+.281f*shake;
    c.bow+=(-.168f+.21f*rise)*rest;
    // The eyes acquire the pointer before the chest catches up. During an
    // orbit the body turns over planted paws, a quarter turn per stride.
    float spinWeight=a==Stand?smoothstep(.0f,.395f,confusion):0.f;
    float counter=sin(turning*tau)*spinWeight;
    c.shoulder.x+=.045f*counter;
    c.hip.x-=.046f*counter;
    c.head.x+=spin*.071f*spinWeight;
    c.tilt+=confusion*(.261f+.152f*sin(q))-.085f*counter;
    c.turn+=spinWeight*spin*.289f;
    c.bow+=spinWeight*.098f;
    c.turn+=confusion*.27f*spin;
    c.earFlick+=.91f*confusion;
    c.head.y+=.052f*confusion;

    for(int i=0;i<4;i++) {
        bool front=i<2;
        float side=i%2==0?-1.f:1.f;
        float3 root=(front?c.shoulder:c.hip)+float3(.198f*side,-.018f,0);
        float3 w=float3(side*(front?.211f:.236f),.117f+hop,front?.432f:-.51f);
        float step=max(0.f,(front?1.f:-1.f)*side*kick)*steps;
        w.y+=.209f*step;
        w.z+=side*.155f*steps*cos(q*(a==Dizzy?9.f:6.f));
        float toePitch=-.58f*step,toeLength=.156f;
        float swivel=0.f;
        if(spinWeight>0.f) {
            float p=fract(turning+((side>0)==front?0.f:.5f)+(front?.046f:0.f));
            float u=saturate((p-.55f)/.45f);
            float recovery=u*u*(3.f-2.f*u);
            float pickup=sin(u*M_PI_F)*spinWeight;
            swivel=spinWeight*spin*(p-.275f-recovery)*(.25f*tau);
            w.xz=rot(w.xz,swivel);
            w.y+=pickup*(front?.199f:.152f);
            toePitch-=.561f*pickup;
        }
        w=mix(w,float3(side*(front?.177f:.313f),.114f,front?.361f:-.025f),sit);
        if(front) {
            w.z+=.131f*nose;
            w=mix(w,float3(side*.255f,.113f,1.073f+.168f*extend),bow);
            toeLength+=.086f*bow;
        }
        if(a==Brake) {
            w.z+=front?.56f*plant:-.281f*tuck;
            w.x+=side*(front?.104f:.039f)*tuck;
            w.y+=(front?.083f:.19f)*(1.f-smoothstep(0.f,.27f,t));
            toeLength+=front?.074f*plant:0.f;
        } else if(a==Pivot) {
            float pick=sin(M_PI_F*saturate(t*2.f-((front==(side>0))?0.f:1.f)));
            w.x+=side*.12f*plant+(front?.178f:-.16f)*turn;
            w.z+=side*(front?.25f:-.152f)*turn;
            w.y+=.184f*pick;
            toePitch=-.59f*pick;
        }
        if(a==Yarn&&i==1) {
            float swipe=.5f-.5f*cos(q);
            w+=float3(.26f,.43f,.42f)*swipe;
            toePitch=.27f*swipe;
        }
        bool swipe=front&&(both||(a==Left&&i==0)||(a==Right&&i==1));
        if(swipe) {
            float wind=hold(.0f,.22f,.246f,.439f,t);
            w=mix(w,float3(side*(both?.899f:.848f),1.307f+hop,.455f),wind);
            w=mix(w,float3(side*(both?.334f:.239f),.122f,1.407f),tap);
            toeLength+=.058f*tap;
            toePitch+=1.06f*wind*(1.f-tap);
        }
        if(!front&&both) { w.z-=.243f*back; w.y+=.168f*slam; }
        w=mix(w,float3(.208f*side-.066f,.115f,front?.744f:-.173f),rest);
        w=mix(w,float3(side*.213f,.543f,front?.101f:-.308f),curl);
        w=mix(w,float3(side*(.306f+.085f*kick),.237f+.133f*side*(front?kick:-kick),
                         (front?.303f:-.281f)+side*.176f*cos(9.f*q)),flop);
        toePitch+=flop*(.32f+.53f*side*kick)+curl*.44f;
        c.wrist[i]=w;
        float3 toe=float3(.012f*side,sin(toePitch)*toeLength,cos(toePitch)*toeLength);
        toe.xz=rot(toe.xz,swivel);
        c.foot[i]=w+toe;
        float3 ankle=front?w:w+float3(.022f*side,.165f,-.133f);
        float3 k=gaitJoint(root,ankle,side,front,step);
        if(!front) k=mix(k,float3(side*.32f,.282f,-.043f),max(sit,rest));
        if(front) k=mix(k,mix(root,w,.51f)+float3(.058f*side,-.103f,0),max(rest,bow));
        if(swipe) k+=float3(.141f*side,-.137f,0)*back;
        c.knee[i]=k;
        c.hock[i]=front?mix(k,w,.57f):ankle;
    }
    for(int i=0;i<7;i++) {
        float u=float(i)/6.f;
        float sway=sin(q-1.7f*u), look=pow(max(0.f,cos(c.yaw)),4.f);
        float3 tail=c.hip+float3((-.898f*look+.445f*sway)*sin(1.64f*u),
                    .048f+(1.092f-.267f*look)*u+.083f*u*sin(2*q-u),
                    -.198f-.921f*u+.578f*u*u*u+.119f*u*sway);
        tail.y+=.063f*bow*u;
        tail.x+=.362f*u*plant*sin(q-1.84f*u);
        tail.x+=.279f*spinWeight*spin*u*sin(turning*tau-2.48f*u);
        tail.y-=.157f*spinWeight*u;
        float3 low=float3(-.098f-1.033f*sin(1.71f*u),.138f+.236f*sq(1.f-u)+.122f*sq(u)*sq(sin(q-u)),
                          -.509f-.349f*sin(3.9f*u)+.196f*u*sin(q-.4f));
        float3 tucked=float3(-.152f-.68f*sin(3.771f*u),.142f+.05f*breath*u,-.147f-.743f*cos(3.771f*u));
        tail=mix(mix(tail,low,sit),tucked,rest);
        tail=mix(tail,float3(.302f*sin(2.74f*u),.873f+.37f*cos(u*3.7f),-.461f-.23f*sin(4.97f*u)),curl);
        tail=mix(tail,c.hip+float3(.553f*u*sin(3*q-1.7f*u),-.088f*u,-.214f-.822f*u),flop);
        tail.xz*=min(1.f,1.696f/max(.01f,length(tail.xz)));
        c.tail[i]=tail;
    }
    if(a==Groom) grooming(c,t);
    return c;
}

// Horizontal travel is integrated by Motion. The chest leads the pelvis
// onto a ballistic arc, so the spine pitches up on takeoff and down as
// the forepaws meet the floor. The rear pair finish the push and land later.
inline float jumpArc(float t,float off,float land) {
    float u=saturate((t-off)/(land-off));
    return 4.f*u*(1.f-u);
}

Cat pounceRig(float t,float yaw) {
    Cat c={};
    c.pose=Both; c.phase=t*tau; c.yaw=yaw; c.rollY=.825f;
    float load=hold(0.f,.145f,.153f,.271f,t);
    float brace=hold(.016f,.16f,.185f,.284f,t);
    float front=jumpArc(t,.185f,.764f);
    float rear=jumpArc(t,.241f,.835f);
    float stretch=hold(.18f,.392f,.615f,.822f,t);
    float catchWeight=hold(.69f,.789f,.812f,.981f,t);
    float settle=hold(.773f,.853f,.881f,1.f,t);
    float look=sin(yaw);
    c.hip=float3(0,.81f-.286f*brace+.536f*rear-.229f*settle,
                 -.47f-.117f*brace-.115f*stretch+.119f*settle);
    c.shoulder=float3(0,.836f-.29f*load+.511f*front-.276f*catchWeight,
                      .366f-.152f*load+.102f*stretch+.144f*catchWeight);
    c.arch=.081f*brace-.066f*stretch+.073f*settle;
    c.head=c.shoulder+float3(-.028f*look*front,.532f-.106f*load-.174f*stretch-.086f*catchWeight,
                             .212f+.119f*load+.163f*stretch+.122f*catchWeight);
    c.turn=-look*(.122f*front+.066f*load);
    c.bow=.132f-.071f*load+.122f*hold(.16f,.266f,.30f,.449f,t)
          -.297f*hold(.463f,.691f,.737f,.901f,t);
    c.tilt=.038f*look*(load-front)+.047f*catchWeight;
    c.earFold=.16f*brace+.407f*stretch+.219f*catchWeight;
    c.earFlick=.43f*settle*sin((t-.773f)*tau*6.f);
    c.blink=hold(.728f,.768f,.791f,.865f,t);
    for(int i=0;i<4;i++) {
        bool fore=i<2;
        float side=(i&1)?1.f:-1.f;
        float u=t+.009f*side*(fore?1.f:-1.f);
        float3 base=(fore?c.shoulder:c.hip)+float3(.198f*side,-.018f,0);
        float3 w,ankle;
        float pitch,toeLength,fold;
        if(fore) {
            float up=hold(.162f,.298f,.564f,.748f,u);
            float reach=hold(.193f,.414f,.561f,.745f,u);
            float plant=hold(.561f,.745f,.806f,.982f,u);
            fold=hold(.15f,.238f,.251f,.362f,u)+catchWeight;
            w=float3(side*(.211f+.12f*reach+.091f*plant),
                     .117f+up*(c.shoulder.y-.629f+.228f*reach),
                     .432f+.728f*reach+.416f*plant);
            pitch=.183f*reach-.421f*up*fold;
            toeLength=.156f+.051f*reach+.028f*plant;
            ankle=w;
        } else {
            float push=hold(.225f,.424f,.556f,.817f,u);
            float air=hold(.23f,.367f,.657f,.842f,u);
            float gather=hold(.566f,.737f,.768f,.889f,u);
            fold=brace+.72f*gather+settle;
            w=float3(side*(.236f+.074f*gather),
                     .117f+air*(c.hip.y-.707f+.086f*gather),
                     -.51f-.646f*push+.126f*gather);
            pitch=-2.39f*push;
            toeLength=.156f+.039f*push;
            // Roll off the hind toes before the whole paw leaves the floor.
            w.y=max(w.y,.117f-sin(pitch)*toeLength);
            ankle=w+float3(.022f*side,.165f-.067f*push,-.133f+.272f*push);
        }
        c.wrist[i]=w;
        c.foot[i]=w+float3(.012f*side,sin(pitch)*toeLength,cos(pitch)*toeLength);
        c.knee[i]=gaitJoint(base,ankle,side,fore,fold);
        c.hock[i]=fore?mix(c.knee[i],w,.57f):ankle;
    }
    // Let the unfurling wave travel down the tail, keeping the root
    // attached to the hindquarters even when they absorb the landing.
    float toward=pow(max(0.f,cos(yaw)),4.f);
    for(int i=0;i<7;i++) {
        float u=float(i)/6.f;
        float lag=t-.127f*u;
        float trail=hold(.13f,.342f,.58f,.869f,lag);
        float sway=sin(t*tau-1.7f*u);
        float3 upright=float3((-.898f*toward+.445f*sway)*sin(1.64f*u),
                              .048f+(1.092f-.267f*toward)*u+.083f*u*sin(2.f*t*tau-u),
                              -.198f-.921f*u+.578f*u*u*u+.119f*u*sway);
        float3 extended=float3((.184f*sway-.369f*toward)*u,
                               .048f+u*(.14f+.256f*sin(lag*tau+2.27f)),
                               -.198f-.862f*u);
        float3 p=c.hip+mix(upright,extended,trail);
        p.xz*=min(1.f,1.68f/max(.01f,length(p.xz)));
        c.tail[i]=p;
    }
    return c;
}

float3 headPt(float3 p,constant Cat &c) {
    float3 h=p-c.head;
    h.xz=rot(h.xz,c.turn);
    h.xy=rot(h.xy,-c.tilt);
    h.yz=rot(h.yz,c.bow);
    return h;
}

// Accessories live in head space, so they follow every turn, tilt and roll.
// Gravity picks where the pompom hangs. Solve it once per frame.
inline void wearAccessory(thread Cat &c,int accessory) {
    c.accessory=accessory;
    if(accessory==0) return;
    float3 down=float3(0,-1,0);
    down.xy=rot(down.xy,-c.topple); down.yz=rot(down.yz,-c.tumble);
    down.xz=rot(down.xz,c.turn); down.xy=rot(down.xy,-c.tilt); down.yz=rot(down.yz,c.bow);
    down.y=min(down.y,.15f);
    c.hatBend=float3(.040f,.760f,.010f);
    c.hatTip=c.hatBend+.365f*normalize(float3(.62f,.30f,.75f)+.55f*down);
}
struct Hat { float d, trim; };
Hat santaHat(float3 h,constant Cat &c) {
    // Skip the detail far away. The bound stays below the true distance.
    float away=length(h-float3(.07f,.62f,.08f))-.62f;
    if(away>.25f) return {away,away};
    float fluff=.007f*sin(41.f*h.x)*sin(43.f*h.y+1.f)*sin(39.f*h.z);
    float3 q=h-float3(0,.462f,.035f);
    float brim=length(float2(length(q.xz)-.245f,q.y))-.078f;
    float trim=min(brim,length(h-c.hatTip)-.104f)+fluff;
    float cone=cap(h,float3(0,.450f,.032f),c.hatBend,.262f,.128f);
    cone=blend(cone,cap(h,c.hatBend,c.hatTip,.128f,.055f),.070f);
    return {min(cone,trim),trim};
}

struct Field { float d, head, ear, plume, point, feet, tongue, hat; };
Field field(float3 p,constant Cat &c) {
    float3 h=headPt(p,c);
    float3 q=h; q.x=abs(q.x);
    float head=ell(h,float3(.57f-.135f*h.y,.529f,.511f));
    // Soft tapered ear cones merge into the same surface as the forehead.
    float3 earP=q-float3(.289f,.215f,.005f);
    float s=saturate(earP.y/.65f);
    float fold=earBend(c.earFold,c.earFlick,c.earRub,sign(h.x));
    earP.z+=.418f*fold*s;
    earP.x-=.125f*fold*s;
    earP.y+=.183f*fold*s;
    earP.x-=.087f*s; earP.z*=1.21f;
    float ear=length(float3(earP.x,earP.y-.65f*s,earP.z))-mix(.282f,.044f,s*s*.25f+s*.75f);
    head=blend(head,ear,.145f);
    // Smooth chest and haunch masses flow directly into the lower limbs.
    float3 along=p;
    along.y-=c.arch*max(0.f,1.f-sq(p.z/.54f));
    float body=cap(along,c.hip,c.shoulder,.421f,.377f);
    body=blend(body,cap(p,c.shoulder,c.head,.36f,.317f),.204f);
    float feet=10;
    for(int i=0;i<4;i++) {
        bool front=i<2;
        float3 base=(front?c.shoulder:c.hip)+float3(i%2==0?-.198f:.198f,-.018f,0);
        float3 k=c.knee[i], w=c.wrist[i], f=c.foot[i], ankle=c.hock[i];
        float limb=cap(p,base,k,front?.195f:.24f,front?.15f:.168f);
        limb=blend(limb,cap(p,k,ankle,front?.151f:.166f,.137f),.067f);
        limb=blend(limb,cap(p,ankle,w,.144f,.126f),.058f);
        // Longitudinal arch and a broad sole, continuous with the wrist.
        // Flatten in the direction perpendicular to the paw, even as it swings.
        float3 axis=normalize(f-w+float3(0,0,.00001f));
        float3 up=normalize(cross(axis,float3(1,0,0)));
        float3 local=p-w;
        float paw=cap(local+up*(.26f*dot(local,up)),float3(0),f-w,.127f,.116f);
        float contact=1.f-smoothstep(.126f,.28f,w.y);
        float sole=mix(.04f,.012f,contact);
        paw=-blend(-paw,p.y-sole,.037f);
        feet=min(feet,paw);
        limb=blend(limb,paw,.123f);
        limb=-blend(-limb,p.y-.009f,.065f);
        body=blend(body,limb,front?.104f:.128f);
    }
    float tail=10, point=0;
    for(int j=0;j<6;j++) {
        float3 a=c.tail[j],b=c.tail[j+1],v=b-a;
        float u=saturate(dot(p-a,v)/max(.0001f,dot(v,v)));
        float k=(float(j)+u)/6.f;
        float d=length(p-a-u*v)-(.129f-.048f*k+.015f*sin(3.f*k));
        if(d<tail) { point=k;tail=d; }
    }
    body=blend(body,tail,.065f);
    float tongue=10.f;
    if(c.lap>.001f && dot(h,h)<.77f) {
        float3 tip=tongueTip(c.lap,c.pull);
        float3 lip=float3(0,-.222f,.449f);
        float3 mid=mix(lip,tip,.49f)+float3(0,.0f,.018f)*c.lap;
        float width=.043f*smoothstep(0.f,.32f,c.lap);
        float3 pt=h; pt.x*=.632f;
        tongue=blend(cap(pt,lip,mid,width,width),cap(pt,mid,tip,width,width),.023f);
    }
    float fur=blend(body,head,c.pose==Groom?.047f:.126f);
    float hat=c.accessory==1?santaHat(h,c).d:10.f;
    return {min(min(fur,tongue),hat),head,ear,tail,point,feet,tongue,hat};
}

float3 shade(float3 p, float3 rd, constant Cat &c) {
    Field f=field(p,c);
    float3 eps=float3(.004,0,0);
    float3 n=normalize(float3(field(p+eps.xyz,c).d-field(p-eps.xyz,c).d,
                              field(p+eps.yxz,c).d-field(p-eps.yxz,c).d,
                              field(p+eps.yzx,c).d-field(p-eps.yzx,c).d));
    float3 h=headPt(p,c);
    float3 w=h; w.x=abs(w.x);
    // Seal point with white mittens: dark mask, ears, legs and tail, a brown
    // saddle that fades down the flanks, and a cream bib.
    float3 seal=float3(.205f,.145f,.125f);
    float3 saddle=float3(.455f,.350f,.285f);
    float3 fawn=float3(.735f,.615f,.495f);
    float3 cream=float3(.965f,.915f,.825f);
    float3 white=float3(1.f,.985f,.955f);

    // Height around the spine, measured from the rig so it follows every pose.
    float3 spine=c.shoulder-c.hip;
    float span=max(.001f,length(spine));
    float3 fwd=spine/span;
    float3 r=p-c.hip-fwd*clamp(dot(p-c.hip,fwd),0.f,span);
    float3 dorsal=normalize(float3(0,1,0)-fwd*fwd.y+float3(0,0,-.0002f));
    float v=dot(r,dorsal)/.40f;
    float3 coat=mix(fawn,saddle,smoothstep(-.42f,.38f,v));
    coat=mix(coat,saddle*.80f,.75f*smoothstep(.50f,.98f,v));
    coat=mix(coat,cream,1.f-smoothstep(-.92f,-.45f,v));
    float under=1.f-smoothstep(-.95f,-.62f,v);
    float reach=dot(p-c.hip,fwd)/span;
    coat=mix(coat,white,.8f*under*smoothstep(.35f,.75f,reach)*(1.f-smoothstep(.12f,.26f,abs(p.x))));
    float bib=smoothstep(.10f,.27f,p.z-c.shoulder.z)*(1.f-smoothstep(.20f,.37f,abs(p.x-c.shoulder.x)));
    coat=mix(coat,cream,bib);
    coat=mix(coat,white,bib*(1.f-smoothstep(.08f,.20f,abs(p.x-c.shoulder.x))));

    // Leg position runs 0 hip, 1 knee, 2 hock, 3 wrist, 4 toes.
    // Color only the nearest leg, so crossing legs never tint each other.
    float near=10.f, along=0.f;
    bool front=false;
    for(int i=0;i<4;i++) {
        bool fore=i<2;
        float3 at[5]={(fore?c.shoulder:c.hip)+float3(i%2==0?-.198f:.198f,-.018f,0),
                      c.knee[i],c.hock[i],c.wrist[i],c.foot[i]};
        float4 from=fore?float4(.195f,.151f,.144f,.127f):float4(.240f,.166f,.144f,.127f);
        float4 to=fore?float4(.150f,.137f,.126f,.116f):float4(.168f,.137f,.126f,.116f);
        float best=10.f, sum=0.f, total=0.f;
        for(int j=0;j<4;j++) {
            float3 e=at[j+1]-at[j];
            float k=saturate(dot(p-at[j],e)/(dot(e,e)+.00001f));
            float d=length(p-at[j]-k*e)-mix(from[j],to[j],k);
            // Weigh neighboring segments so a bent joint fades without an edge.
            float w=exp(-max(d,-.2f)/(fore?.030f:.060f));
            sum+=w*(float(j)+k); total+=w;
            best=min(best,d);
        }
        if(best<near) { near=best; along=sum/max(total,1e-6f); front=fore; }
    }
    float on=1.f-smoothstep(.040f,.115f,near);
    float3 leg=front?mix(saddle,seal,smoothstep(.35f,.95f,along)):
                     mix(mix(fawn,saddle,smoothstep(1.05f,1.50f,along)),seal,smoothstep(1.30f,2.05f,along));
    leg=mix(leg,white,front?smoothstep(2.62f,2.74f,along):smoothstep(2.08f,2.24f,along));
    coat=mix(coat,leg,on*(front?smoothstep(.25f,.80f,along):smoothstep(.70f,1.30f,along)));
    // The tail can pass through a curled paw. Keep the mitten white there.
    if(f.plume<.012f && !(near<.055f && along>1.85f)) coat=mix(coat,seal,smoothstep(.02f,.26f,f.point));

    float face=1.f-smoothstep(.004f,.050f,f.head);
    if(face>0.f) {
        float3 head=mix(fawn,saddle,.55f*smoothstep(.10f,-.30f,h.z));
        head=mix(head,cream,.72f*exp(-sq(w.x/.17f)-sq((h.y-.47f)/.13f))*smoothstep(-.08f,.14f,h.z));
        // Mask around the eyes, nose and chin, with a narrow peak on the brow.
        float mask=length(float2(w.x/.465f,(h.y+.070f)/.355f));
        float peak=length(float2(w.x/.250f,(h.y-.080f)/.310f));
        float m=-blend(-(1.f-smoothstep(.74f,1.18f,mask)),-(.92f*(1.f-smoothstep(.45f,1.20f,peak))),.35f);
        m=saturate(m);
        m*=smoothstep(.02f,.20f,h.z);
        head=mix(head,seal,m);
        head=mix(head,float3(.93f,.56f,.48f),.42f*c.affect.y*(1.f-m)*exp(-sq((w.x-.42f)/.12f)-sq((h.y+.17f)/.09f))*smoothstep(.10f,.28f,h.z));
        if(h.y>.24f) {
            head=mix(head,seal,smoothstep(.33f,.47f,h.y+.32f*(w.x-.28f)));
            float inner=abs(w.x-.30f-(h.y-.31f)*.152f)+.345f*(h.y-.36f);
            float fold=earBend(c.earFold,c.earFlick,c.earRub,sign(h.x));
            float facing=h.z+.418f*fold*saturate((h.y-.215f)/.65f);
            float ear=(1.f-smoothstep(.085f,.120f,inner))*smoothstep(.37f,.426f,h.y)*smoothstep(.015f,.044f,facing);
            head=mix(head,float3(.66f,.47f,.42f),ear);
        }
        coat=mix(coat,head,face);
    }
    // Restrained value range so the cat still reads at a 48-point cursor scale.
    float light=dot(n,normalize(float3(-.32f,.84f,.43f)));
    float ao=clamp(field(p+n*.20f,c).d/.20f,0.f,1.f);
    float rim=1.f-saturate(dot(n,-rd));
    float shadow=.027f*(1.f-light)+.225f*(1.f-ao)+.047f*pow(rim,3.f);
    if(f.feet<.13f && p.y<.32f) {
        float shade=(1.f-smoothstep(.06f,.26f,p.y))*(1.f-smoothstep(.025f,.115f,f.feet));
        coat=mix(coat,float3(.78f,.70f,.62f),shade*.34f);
    }
    float3 rgb=coat*(1.f-float3(.74f,.94f,1.06f)*shadow)+float3(.016f,.029f,.051f)*max(0.f,light)
        +float3(.115f,.092f,.080f)*(1.f-dot(coat,float3(.3f,.6f,.1f)))*(.75f*saturate(light)+.45f*pow(rim,2.f));
    if (f.head<.014f && h.z>.12f && (c.pose!=Groom || f.feet>.015f)) {
        float2 uv=float2(w.x-.247f,h.y+.041f);
        float2 pupil=uv*float2(1.055f,1.f);
        pupil.y-=.314f*uv.x*c.affect.z;
        pupil.y*=1.f+1.61f*c.affect.z;
        pupil*=1.f-.162f*c.affect.w;
        float d=length(pupil*float2(1.f,1.f+3.1f*c.blink*c.blink));
        float3 ink=float3(.138f,.096f,.087f);
        float3 ring=float3(1.f,.992f,.937f);
        float arcy=uv.y-(.031f-4.45f*sq(uv.x))*(c.drowsy>.25f?-1.f:1.f);
        float arc=length(float2(max(abs(uv.x)-.076f,0.f),arcy));
        if(c.spiral>.45f) {
            float r=length(uv);
            float theta=atan2(uv.y,uv.x);
            float spiral=abs(fract(12.22f*r-theta/tau+.13f*sin(c.phase*6.f))-.5f);
            float line=max(smoothstep(.237f,.389f,spiral),1.f-smoothstep(.012f,.034f,r));
            rgb=mix(rgb,mix(ring,ink,line),1.f-smoothstep(.129f,.15f,r));
        } else {
            // Close the lids continuously during a deliberate slow blink.
            float closed=c.affect.x>0.f?smoothstep(.51f,.89f,c.blink):step(.73f,c.blink);
            float3 lids=mix(rgb,float3(.80f,.67f,.54f),1.f-smoothstep(.016f,.030f,arc));
            // Blue iris, lighter towards the lower rim, with a dark lash line.
            float3 iris=mix(float3(.25f,.46f,.72f),float3(.55f,.77f,.93f),smoothstep(.07f,-.10f,uv.y));
            float3 eye=mix(ink*.6f,iris,smoothstep(.066f,.078f,d));
            eye=mix(eye,ink*.7f,smoothstep(.134f,.148f,d));
            eye=mix(eye,float3(1,.97,.90),1.f-smoothstep(.012f,.025f,length(uv-float2(sign(h.x)*.032f,.043f))));
            rgb=mix(mix(rgb,eye,1.f-smoothstep(.144f,.158f,d)),lids,closed);
        }
        float2 snout=float2(w.x,h.y+.139f);
        float nose=length(snout*float2(.84f,1.20f));
        rgb=mix(rgb,float3(.075f,.052f,.052f),1.f-smoothstep(.028f,.040f,nose));
        if(c.voice>.06f) {
            float2 mouth=snout+float2(0,.042f+.081f*c.voice);
            float m=length(mouth*float2(1.08f,1.f/c.voice));
            rgb=mix(rgb,mouth.y<-.009f?float3(.995f,.476f,.492f):float3(.398f,.179f,.16f),1.f-smoothstep(.094f,.106f,m));
            float tooth=abs(mouth.x-.047f)-.37f*(mouth.y-.008f);
            if(mouth.y>.008f && m<.093f) rgb=mix(rgb,ring,1.f-smoothstep(-.005f,.007f,tooth));
        } else {
            float lip=length(float2(snout.x-.046f,snout.y+.025f));
            if(snout.y<-.034f && snout.x<.095f) rgb=mix(rgb,float3(.075f,.052f,.052f),.81f*(1.f-smoothstep(.003f,.014f,abs(lip-.044f))));
        }
    }
    // A lifted paw turns the sole outward. Four small warm pads stay
    // attached to the underside as the wrist bends and the toes unfold.
    if(abs(c.push)>.42f && f.feet<.071f) {
        int i=c.push>0.f?1:0;
        float3 joint=c.wrist[i], axis=normalize(c.foot[i]-joint);
        float3 sole=normalize(cross(float3(1,0,0),axis));
        float3 local=p-joint;
        float2 uv=float2(dot(local,cross(axis,sole)),dot(local,axis));
        float center=length((uv-float2(0,.029f))*float2(.82f,1.f))-.061f;
        float toe=length(float2(abs(uv.x)-.063f,uv.y-.145f))-.028f;
        toe=min(toe,length(uv-float2(0,.176f))-.032f);
        float pad=(1.f-smoothstep(-.006f,.009f,min(toe,center)))*smoothstep(.031f,.056f,dot(local,sole));
        rgb=mix(rgb,float3(.714f,.409f,.377f),pad*smoothstep(.42f,.88f,abs(c.push)));
    }
    if(f.tongue<.004f) {
        float seam=exp(-sq(h.x/.012f)-sq((h.y+.262f)/.03f));
        rgb=mix(float3(.731f,.188f,.247f),float3(1.f,.478f,.542f),
                saturate(.32f+.22f*light+.18f*ao-.34f*seam+.52f*smoothstep(.24f,.338f,-h.y)));
    }
    if(f.hat<.004f) {
        float3 cloth=float3(.835f,.125f,.145f);
        float3 wool=float3(1.f,.985f,.955f);
        bool trimmed=santaHat(h,c).trim<.004f;
        rgb=(trimmed?wool:cloth)*(1.f-float3(.62f,.70f,.72f)*(1.35f*shadow));
        if(trimmed) rgb-=float3(.10f,.09f,.07f)*pow(rim,2.f); // Keep white wool apart from the white outline.
        else rgb+=float3(.11f,.045f,.045f)*saturate(light);
    }
    return saturate(rgb);
}

float4 renderSample(float2 uv, constant Cat &c) {
    float3 rd=normalize(float3(0,-.404026f,-1.f));
    float3 up=float3(0,-rd.z,rd.y);
    float3 origin=float3(uv.x,1.13f,0.f)-uv.y*up-3.f*rd;
    origin.xz=rot(origin.xz,c.yaw); rd.xz=rot(rd.xz,c.yaw);
    if(c.topple!=0.f||c.tumble!=0.f) {
        float3 pivot=float3(0,c.rollY,0);
        origin-=pivot;
        origin.xy=rot(origin.xy,-c.topple);
        rd.xy=rot(rd.xy,-c.topple);
        origin.yz=rot(origin.yz,-c.tumble);
        rd.yz=rot(rd.yz,-c.tumble);
        origin+=pivot;
    }
    float t=.58f, best=1.f, at=0.f;
    for(int i=0;i<64 && t<5.46f;i++) {
        float d=field(origin+t*rd,c).d;
        if(d<best){best=d;at=t;}
        if(d<.0011f)break;
        t+=max(.002f,.86f*d);
    }
    float alpha=1.f-smoothstep(.046f,.075f,best);
    float3 rgb=best<.014f ? shade(origin+at*rd,rd,c) : float3(1);
    rgb=mix(rgb,float3(1),smoothstep(.001f,.014f,best));
    return float4(rgb*alpha,alpha);
}

// Cross-fade the transforms before evaluating the surface. The paws, face and
// tail stay connected even when the locomotion and gesture clocks differ.
void crossfade(thread Cat &c,thread const Cat &prev,float a) {
    // The controller already eased this weight. A second smoothstep here
    // concentrates a short reaction into just two or three display frames.
    float f=saturate(a);
    if(f<.5f) c.pose=prev.pose;
    c.yaw=prev.yaw+f*atan2(sin(c.yaw-prev.yaw),cos(c.yaw-prev.yaw));
    c.arch=mix(prev.arch,c.arch,f); c.blink=mix(prev.blink,c.blink,f);
    c.voice=mix(prev.voice,c.voice,f); c.tilt=mix(prev.tilt,c.tilt,f);
    c.bow=mix(prev.bow,c.bow,f); c.turn=mix(prev.turn,c.turn,f);
    c.earFold=mix(prev.earFold,c.earFold,f); c.earFlick=mix(prev.earFlick,c.earFlick,f);
    c.topple=mix(prev.topple,c.topple,f); float arc=c.tumble-prev.tumble;
    c.tumble=prev.tumble+f*atan2(sin(arc),cos(arc));
    c.rollY=mix(prev.rollY,c.rollY,f); c.spiral=mix(prev.spiral,c.spiral,f);
    c.drowsy=mix(prev.drowsy,c.drowsy,f);
    c.lap=mix(prev.lap,c.lap,f); c.pull=mix(prev.pull,c.pull,f);
    c.earRub=mix(prev.earRub,c.earRub,f);
    c.affect=mix(prev.affect,c.affect,f);
    c.push=mix(prev.push,c.push,f);
    c.head=mix(prev.head,c.head,f); c.shoulder=mix(prev.shoulder,c.shoulder,f); c.hip=mix(prev.hip,c.hip,f);
    for(int j=0;j<4;j++) {
        c.knee[j]=mix(prev.knee[j],c.knee[j],f);
        c.hock[j]=mix(prev.hock[j],c.hock[j],f);
        c.wrist[j]=mix(prev.wrist[j],c.wrist[j],f);
        c.foot[j]=mix(prev.foot[j],c.foot[j],f);
    }
    for(int j=0;j<7;j++) c.tail[j]=mix(prev.tail[j],c.tail[j],f-.084f*float(j)*f*(1.f-f));
}

float4 project(float3 p,thread const Cat& c) {
    p.y-=c.rollY;
    p.yz=rot(p.yz,c.tumble);
    p.xy=rot(p.xy,c.topple);
    p.y+=c.rollY;
    p.xz=rot(p.xz,-c.yaw);
    return float4(128.f+float2(p.x,-.92718f*(p.y-1.13f)+.37461f*p.z)*(256.f/3.86f),p.y,p.z);
}
float3 facePoint(float3 h,thread const Cat& c) {
    h.yz=rot(h.yz,-c.bow);
    h.xy=rot(h.xy,c.tilt);
    h.xz=rot(h.xz,-c.turn);
    return c.head+h;
}

// The gesture changes the wrist and toe targets. Solve the elbow or stifle
// after moving the spine so that all four limbs keep their normal attachments.
inline void placePaw(thread Cat &c,int i,float3 wrist,float3 toe,float fold) {
    float side=(i&1)?1.f:-1.f;
    bool front=i<2;
    float3 base=(front?c.shoulder:c.hip)+float3(.198f*side,-.018f,0);
    float3 ankle=front?wrist:wrist+float3(.022f*side,.165f,-.133f);
    float3 joint=gaitJoint(base,ankle,side,front,fold);
    c.knee[i]=joint;
    c.hock[i]=front?mix(joint,wrist,.57f):ankle;
    c.wrist[i]=wrist;
    c.foot[i]=wrist+toe;
}

// The window follows the flight arc. In local space the chest reaches out
// first, then takes the weight while the hindquarters swing underneath.
inline void edgeArrival(thread Cat &c,float t) {
    if(t>=1.f) return;
    float3 pelvis=c.hip;
    float up=1.f-smoothstep(.18f,.55f,t);
    float flight=1.f-smoothstep(.44f,.72f,t);
    float dive=hold(.31f,.61f,.65f,.79f,t);
    float catchWeight=hold(.61f,.754f,.763f,.901f,t);
    float settle=hold(.683f,.781f,.796f,.929f,t);
    float spring=hold(.799f,.891f,.899f,1.f,t);
    float reach=flight+.24f*hold(0.f,.33f,.46f,.624f,t);
    c.shoulder+=float3(0,.181f*up-.066f*dive-.276f*catchWeight+.053f*spring,
                       .091f*reach+.081f*catchWeight);
    c.hip+=float3(0,-.097f*up+.152f*dive-.219f*settle+.031f*spring,
                  -.092f*flight+.089f*settle);
    c.arch+=-.052f*flight+.058f*dive+.075f*catchWeight;
    c.head+=float3(-.03f*sin(c.yaw)*flight,.116f*up-.143f*dive-.306f*catchWeight+.069f*spring,
                   .234f*reach+.078f*dive+.176f*catchWeight);
    float watch=1.f-smoothstep(.774f,1.f,t);
    c.turn=mix(c.turn,-.22f*sin(c.yaw),watch);
    c.bow+=.191f*up-.304f*dive-.143f*catchWeight+.055f*spring;
    c.tilt=mix(c.tilt,.042f*sin(c.yaw)*sin(t*tau),watch);
    c.blink=mix(c.blink,hold(.685f,.731f,.759f,.83f,t),watch);
    c.earFold=.369f*flight+.256f*settle;
    c.earFlick=mix(c.earFlick,.58f*hold(.736f,.83f,.87f,.98f,t)*sin((t-.746f)*tau*6.f),watch);

    // Match the remaining distance on the screen from the instant a paw
    // touches down. Convert from sprite widths to 3D rig units.
    float contact=.09f*3.86f;
    float remaining=contact*sq(max(0.f,(.76f-t)/.10f));
    float facing=1.f-2.f*smoothstep(.03f,.95f,-sin(c.yaw));
    for(int i=0;i<4;i++) {
        bool front=i<2;
        float side=(i&1)?1.f:-1.f;
        float lead=side*facing;
        float3 wrist=c.wrist[i];
        float pitch,fold,span;
        float push=1.f-smoothstep(.307f,.601f,t);
        if(front) {
            float raised=1.f-smoothstep(.394f+lead*.021f,.66f,t);
            float open=hold(0.f,.344f,.45f,.66f,t);
            float lower=saturate((t-.45f)/.21f);
            float extension=mix(.774f,contact,sq(lower)*lower*(.58f+.42f*lower));
            wrist.x+=side*.096f*raised;
            wrist.y+=raised*(.475f+.114f*open+.051f*lead);
            wrist.z+=t<.66f ? extension-.129f*(1.f-smoothstep(0.f,.325f,t))-.063f*lead*raised : remaining;
            pitch=raised*(.158f-.506f*smoothstep(.328f,.58f,t));
            span=.156f+.042f*raised;
            fold=catchWeight;
        } else {
            float raised=1.f-smoothstep(.55f+lead*.022f,.73f,t);
            float gather=hold(.313f,.596f,.621f,.73f,t);
            wrist.x+=side*.055f*gather;
            wrist.y+=raised*(.313f+.202f*gather+.05f*lead);
            wrist.z+=t<.73f ? contact*sq(.3f)-(.686f+.079f*lead)*push+.114f*gather : remaining;
            pitch=-2.361f*push-.419f*gather;
            span=.156f+.031f*push;
            fold=settle+gather;
        }
        float3 base=(front?c.shoulder:c.hip)+float3(.198f*side,-.018f,0);
        float3 ankle=front?wrist:wrist+float3(.022f*side,.165f-.073f*push,-.133f+.274f*push);
        c.knee[i]=gaitJoint(base,ankle,side,front,fold);
        c.hock[i]=front?mix(c.knee[i],wrist,.57f):ankle;
        c.wrist[i]=wrist;
        c.foot[i]=wrist+float3(.012f*side,span*sin(pitch),span*cos(pitch));
    }
    // The tail catches up last. Follow the pelvis throughout and recover
    // the animated idle curve at the current breathing phase.
    for(int i=0;i<7;i++) {
        float u=float(i)/6.f, lag=t-.126f*u;
        float trailing=1.f-smoothstep(.41f,.807f,lag);
        float flick=hold(.605f,.739f,.752f,.874f,lag);
        float3 extended=float3(u*(.212f*sin(lag*tau-1.4f*u)-.37f*sq(cos(c.yaw))),
                               .048f+u*(.31f-.301f*cos(lag*tau))+.159f*u*u,
                               -.198f-.867f*u);
        float3 tail=c.hip+mix(c.tail[i]-pelvis,extended,trailing);
        tail.x+=.173f*u*flick;
        tail.z-=.232f*u*flick;
        tail.xz*=min(1.f,1.696f/max(.01f,length(tail.xz)));
        c.tail[i]=tail;
    }
}

// Action IDs and durations come from Trick in Motion.swift. Each movement
// returns to its ordinary stand or sit pose at the end of the local clock.
Cat trickRig(int action,float t,float yaw,float lead,float basePhase) {
    bool seated=action==2||action==3||action==5||action==7;
    Cat c=animate(seated?Sit:Stand,basePhase,yaw,1.f,0.f,0.f,0.f,1.f,0.f);
    if(t<=0.f||t>=1.f) return c;
    float3 pelvis=c.hip;
    float q=t*tau;
    float weight=hold(.0f,.128f,.857f,1.f,t);
    c.turn*=1.f-.74f*weight;
    c.tilt*=1.f-.57f*weight;
    c.phase=q;
    float tailWave=0.f;
    if(action==1||action==4) {
        // Kneading alternates the load between two forepaws. In the dance
        // a diagonal pair steps together and the head follows half a beat late.
        bool dance=action==4;
        float phase=(t-.071f)*tau*(dance?2.5f:3.f);
        float beat=lead*sin(phase)*weight;
        float lag=lead*sin(phase-.57f)*weight;
        float pulse=weight*sq(cos(phase));
        c.hip+=dance?float3(-.093f*lag,.063f*pulse,0):float3(.037f*lag,-.087f*weight,0);
        c.shoulder+=float3((dance?.153f:.093f)*beat,
                           (dance?.083f:-.219f)*weight-(dance?.103f:.042f)*pulse,
                           (dance?-.03f:.11f)*weight);
        c.head+=dance?float3(.214f*lag,.089f*weight-.12f*pulse,-.066f*weight)
                     :float3(.082f*lag,-.316f*weight-.068f*pulse,.186f*weight);
        c.tilt+=(dance?-.317f:-.098f)*lag;
        c.turn+=(dance?.245f:.071f)*beat;
        c.bow+=(dance?.091f:-.225f)*weight;
        c.earFlick+=.31f*lag;
        c.blink=mix(c.blink,dance?hold(.39f,.48f,.61f,.706f,t):.83f+.116f*pulse,weight);
        c.voice=dance?.53f*weight*(1.f-.76f*pulse):0.f;
        tailWave=dance?-.374f*lag:.151f*lag;
        for(int i=0;i<4;i++) {
            float s=(i&1)?1.f:-1.f;
            bool fore=i<2;
            float step=max(0.f,(fore?-s:s)*beat);
            step*=step;
            float3 w=c.wrist[i], toe=c.foot[i]-w;
            if(dance) {
                w+=float3(s*(fore?.193f:.094f)*step,(fore?.391f:.232f)*step,
                          (fore?.19f:.081f)*step);
                toe.y-=.088f*step;
            } else if(fore) {
                w+=float3(.046f*s*weight,.307f*step,.343f*weight-.186f*step);
                toe+=float3(0,-.091f*step,.065f*weight-.082f*step);
            }
            placePaw(c,i,w,toe,step);
        }
    } else if(action==2) {
        // Follow each eye in head space while it is covered. The first paw
        // slips down, comes back, then the opposite one peeks out.
        float hide=hold(.059f,.258f,.818f,.984f,t);
        float first=hold(.337f,.446f,.543f,.648f,t);
        float second=hold(.617f,.715f,.787f,.925f,t);
        float look=lead*(first-second);
        c.pose=Groom; // the paw surface occludes the eye markings
        c.shoulder+=float3(.064f*look,-.10f*hide,.05f*hide);
        c.head+=float3(.122f*look,-.201f*hide+.076f*abs(look),.047f*hide);
        c.turn+=.174f*look;
        c.tilt+=.239f*look-.108f*lead*hide;
        c.bow-=.173f*hide-.122f*abs(look);
        c.earFold+=.212f*hide;
        c.earFlick+=.61f*look;
        c.blink=mix(c.blink,1.f-smoothstep(.03f,.54f,abs(look)),hide);
        tailWave=.171f*look;
        for(int i=0;i<2;i++) {
            float s=i==0?-1.f:1.f;
            float slip=s*lead>0.f?first:second;
            float3 w=c.wrist[i], toe=c.foot[i]-w;
            float3 hand=float3(s*(.231f+.196f*slip),-.161f-.341f*slip,.582f-.122f*slip);
            float3 target=facePoint(hand,c);
            float3 tip=facePoint(hand+float3(.013f*s,.224f,-.022f),c);
            w=mix(w,target,hide);
            w.z+=.84f*hide*(1.f-hide);
            placePaw(c,i,w,mix(toe,tip-target,hide),hide);
        }
    } else if(action==3||action==5) {
        // A quick overhead scoop with a head cock, or an open-armed hug
        // that draws both forepaws in and gives one little squeeze.
        bool hug=action==5;
        float study=hug?0.f:hold(.0f,.161f,.21f,.361f,t);
        float lift=hug?hold(.034f,.245f,.795f,.993f,t):hold(.212f,.39f,.69f,.907f,t);
        float close=hug?hold(.398f,.627f,.815f,.991f,t):hold(.429f,.548f,.729f,.907f,t);
        float reach=lift*(1.f-close);
        float squeeze=close*sq(sin(q*(hug?3.6f:2.f)));
        c.shoulder+=float3(.072f*lead*study,.132f*lift-.085f*close,.036f*close);
        c.head+=float3(.146f*lead*study,.159f*lift-.191f*close-.058f*squeeze,-.073f*reach);
        c.tilt+=lead*(.406f*study+(hug?.197f:-.122f)*close);
        c.turn+=lead*(.179f*study-.135f*reach);
        c.bow+=(hug?.112f:.31f)*reach-.177f*close;
        c.blink=mix(c.blink,1.f,close);
        c.voice=hug?.65f*reach:.21f*reach;
        c.earFlick+=lead*(study-.36f*squeeze);
        tailWave=.116f*lead*(study-reach);
        for(int i=0;i<2;i++) {
            float s=i==0?-1.f:1.f;
            float3 w=c.wrist[i], toe=c.foot[i]-w;
            float3 open=hug?float3(s*.917f,1.183f,.519f):float3(s*.598f+.13f*lead,1.635f,.766f);
            float3 clasp=hug?float3(s*.244f,.863f+.092f*lead*s-.065f*squeeze,.873f)
                            :float3(s*.168f+.125f*lead,.983f-.064f*squeeze,.978f);
            float3 axis=hug?float3(s*.139f,.083f,.093f):float3(-.042f*s,.154f,.126f);
            axis=mix(axis,float3(-s*(hug?.155f:.049f),.061f,.107f),close);
            w=mix(w,mix(open,clasp,close),lift);
            w.z+=.646f*lift*(1.f-lift);
            placePaw(c,i,w,mix(toe,axis,lift),lift);
        }
    } else if(action==6) {
        // Plant all four feet, compress, then spring vertically. The forepaws
        // fold inward during flight, with the haunches landing a beat later.
        float low=hold(.0f,.132f,.158f,.262f,t);
        float rise=jumpArc(t,.209f,.686f);
        float rear=jumpArc(t,.246f,.719f);
        float land=hold(.621f,.74f,.755f,.903f,t);
        float rebound=hold(.782f,.886f,.89f,1.f,t);
        c.hip.y+=-.283f*low+.556f*rear-.243f*land+.036f*rebound;
        c.shoulder.y+=-.301f*low+.556f*rise-.265f*land+.054f*rebound;
        c.head+=float3(.06f*lead*rise,-.411f*low+.461f*rise-.359f*land+.091f*rebound,
                       .155f*(low+land)-.12f*rise);
        c.tilt+=.136f*lead*rise;
        c.bow+=.178f*rise-.154f*land;
        c.voice=.78f*rise;
        c.blink=mix(c.blink,max(.84f*low,land),weight);
        c.earFold+=.364f*rise+.19f*land;
        c.earFlick+=.58f*lead*rebound;
        tailWave=.172f*lead*rise;
        for(int i=0;i<4;i++) {
            float s=(i&1)?1.f:-1.f;
            bool fore=i<2;
            float air=fore?rise:rear;
            float3 w=c.wrist[i], toe=c.foot[i]-w;
            w+=float3((fore?-.051f:.028f)*s,(fore?.822f:.537f),(fore?.183f:-.146f))*air;
            toe+=float3(0,-.148f,-.094f)*air;
            placePaw(c,i,w,toe,air);
        }
    } else if(action==7) {
        // Roll around the long axis of a tucked body, then rock back onto
        // the seated haunches. Fold the ears and pedal the paws on the back.
        float roll=hold(.01f,.17f,.655f,.809f,t);
        float spin=smoothstep(.135f,.681f,t);
        float settle=hold(.704f,.812f,.84f,.995f,t);
        float kick=sin(q*5.f);
        c.topple=lead*(tau*spin-.097f*hold(.0f,.09f,.106f,.208f,t)+.116f*settle);
        c.rollY=.727f;
        c.yaw+=lead*.238f*roll;
        c.hip=mix(c.hip,float3(0,.741f,-.396f),roll);
        c.shoulder=mix(c.shoulder,float3(0,.74f,.204f),roll);
        c.head=mix(c.head,float3(.045f*kick,.742f,.675f),roll);
        c.head+=float3(.161f*lead,.053f,-.013f)*settle;
        c.arch+=.067f*roll;
        c.bow-=.634f*roll;
        c.tilt+=.127f*roll*kick+.258f*lead*settle;
        c.earFold+=.777f*roll;
        c.earFlick+=.59f*lead*settle;
        c.spiral=hold(.007f,.1f,.811f,.93f,t);
        c.blink=mix(c.blink,0.f,weight);
        for(int i=0;i<4;i++) {
            float s=(i&1)?1.f:-1.f;
            bool fore=i<2;
            float pedal=s*(fore?1.f:-1.f)*kick;
            float3 w=c.wrist[i], toe=c.foot[i]-w;
            w=mix(w,float3(.319f*s,.303f+.107f*pedal,(fore?.444f:-.339f)+.12f*pedal),roll);
            float3 knee=c.knee[i], ankle=c.hock[i];
            placePaw(c,i,w,toe,roll);
            if(!fore) {
                c.knee[i]=mix(knee,c.knee[i],roll);
                c.hock[i]=mix(ankle,c.hock[i],roll);
            }
        }
        for(int i=0;i<7;i++) {
            float u=float(i)/6.f;
            float3 p=c.hip+float3(.345f*lead*sin(2.3f*u),-.168f*u,-.211f-.756f*u);
            c.tail[i]=mix(c.tail[i],p,roll);
        }
        return c;
    }
    for(int i=0;i<7;i++) {
        float u=float(i)/6.f;
        float3 p=c.tail[i]+(c.hip-pelvis)*(1.f-.48f*u);
        p.x+=tailWave*u;
        if(seated) p.y+=.146f*sq(u)*weight*sq(sin(2.f*q-u));
        p.xz*=min(1.f,1.696f/max(.01f,length(p.xz)));
        c.tail[i]=p;
    }
    return c;
}

inline float3 earTip(thread const Cat& c,float side) {
    float fold=earBend(c.earFold,c.earFlick,c.earRub,side);
    float height=.65f/(1.f+.183f*fold/.65f);
    return float3(side*(.289f+(.087f+.125f*fold)*height/.65f),.215f+height,-.418f*fold*height/.65f);
}

// The head follows the moving page. A strong flick lifts the near
// forepaw after the gaze leads. Keep the other three contacts planted.
inline void followScroll(thread Cat &c, float4 scroll) {
    float x=scroll.x, y=scroll.y, lift=scroll.z, side=scroll.w;
    float focus=min(1.f,length(scroll.xy));
    if(c.pose==Sleep) {
        // A sleeping cat can peek at the page without getting up.
        c.earFlick+=.68f*focus;
        c.blink-=.73f*focus;
        c.head.y+=.18f*focus;
        c.turn+=.32f*x;
        c.bow+=.14f*y;
        return;
    }
    float lean=.11f*x-.074f*side*lift;
    c.turn+=.55f*x;
    c.bow+=.46f*y+.04f*lift;
    c.tilt-=.099f*x+.071f*side*lift;
    c.head+=float3(lean,.123f*y-.033f*lift,.077f*focus);
    c.shoulder+=float3(.52f*lean,.035f*y-.058f*lift,.035f*focus);
    c.earFlick+=.56f*x+.32f*side*lift;
    c.earFold-=.075f*focus;
    c.blink*=1.f-.9f*focus;
    if(lift>0.f) {
        int i=side>0.f?1:0;
        float3 wrist=c.wrist[i]+lift*float3(.065f*side+.146f*x,.526f+.19f*y,.445f+.074f*abs(x));
        float pitch=.46f*lift+.21f*y*lift;
        float3 toe=float3(.012f*side,.156f*sin(pitch),.156f*cos(pitch));
        placePaw(c,i,wrist,toe,lift);
    }
}

// These are muscle weights, not a second action clock. The controller can
// relax the ears while the tail still flicks, or keep a blink through a turn.
inline void respond(thread Cat &c,float4 face,float4 body,float4 detail) {
    float blink=face.x, lean=face.y, chin=face.z, rub=face.w;
    float tense=body.x, alert=body.y, arch=body.z, swish=body.w;
    float ear=detail.x, paw=detail.y, away=detail.z, rest=detail.w;
    float pull=max(tense*.61f,alert), turn=abs(away);
    c.affect=float4(blink,rub,tense,alert);
    c.blink=mix(max(c.blink,blink),0.f,alert);
    c.earFold+=.15f*rub+.68f*tense-.17f*alert+.13f*arch;
    c.earRub+=.48f*ear+.14f*lean*rub;
    c.earFlick+=.66f*ear-.49f*away;

    // Press the cheek into the stroke, letting the chin lead. For a recoil,
    // the head draws back farther than the chest and the paws stay planted.
    float3 pelvis=c.hip;
    float2 direction=float2(cos(c.yaw),sin(c.yaw));
    c.head.xz+=.19f*lean*direction;
    c.shoulder.xz+=.071f*lean*direction;
    c.head+=float3(.21f*away-.057f*paw,
                   .115f*chin+.104f*rub+.182f*alert-.148f*tense-.147f*arch,
                   .093f*rub-.256f*pull-.133f*turn+.077f*arch);
    c.shoulder+=float3(.062f*away-.084f*paw,.076f*alert-.086f*tense-.064f*arch,
                       .054f*rub-.125f*pull);
    c.hip.y+=.142f*arch+.051f*alert;
    c.arch+=.189f*arch+.086f*pull;
    c.turn+=.273f*lean+1.24f*away;
    c.tilt+=-.301f*lean-.113f*ear+.133f*away;
    c.bow+=.544f*chin+.171f*rub+.091f*alert-.104f*tense-.183f*arch;

    // A soft roll onto one shoulder. Fold the feet toward the chest before
    // rocking onto the back, leaving the head turned toward the viewer.
    float breath=sin(c.phase);
    float shoulder=sin(c.yaw)>0.f?-1.f:1.f;
    if(rest>0.f) {
        float curl=smoothstep(0.f,.72f,rest);
        c.rollY=mix(c.rollY,.626f,curl);
        c.topple+=shoulder*2.47f*smoothstep(.18f,1.f,rest);
        c.hip=mix(c.hip,float3(.072f*shoulder,.671f,-.456f),curl);
        c.shoulder=mix(c.shoulder,float3(.013f*shoulder,.631f+.025f*breath,.194f),curl);
        float orient=smoothstep(.5f,1.f,rest);
        c.head=mix(c.head,float3(.073f*shoulder+.051f*lean,.611f-.031f*chin,.729f),curl);
        c.tilt-=.571f*shoulder*rest;
        c.turn+=orient*(.21f*shoulder+.891f*sin(c.yaw));
        c.bow-=orient*(.464f*abs(sin(c.yaw))+.413f);
        c.earFold+=.414f*rest;
        c.earRub-=.48f*shoulder*orient;
        c.arch*=1.f-curl;
        float2 up=float2(sin(c.topple),cos(c.topple));
        for(int i=0;i<4;i++) {
            float s=(i&1)?1.f:-1.f;
            bool front=i<2;
            float3 w=c.wrist[i], toe=c.foot[i]-w;
            float3 tucked=float3(s*(front?.247f:.314f),.137f+.043f*s*breath,
                                 (front?.195f:-.351f)+.055f*s);
            float3 soft=float3(-.039f*s,.039f,front?-.138f:.136f);
            float3 knee=c.knee[i], ankle=c.hock[i];
            w=mix(w,tucked,curl);
            float height=c.rollY+dot(w.xy-float2(0,c.rollY),up);
            w.xy+=max(.111f-height,0.f)*up;
            placePaw(c,i,w,mix(toe,soft,curl),curl);
            c.knee[i]=mix(knee,c.knee[i],curl);
            c.hock[i]=mix(ankle,c.hock[i],curl);
        }
    }
    // Reach from the wrist with the toes up, then relax the elbow on
    // retraction. The opposite forefoot continues to carry the weight.
    if(paw!=0.f) {
        int i=paw>0.f?1:0;
        float lift=abs(paw), s=sign(paw);
        float3 w=c.wrist[i], toe=c.foot[i]-w;
        c.push=paw;
        float3 reach=c.shoulder+float3(.673f*s,-.095f,.628f);
        w=mix(w,reach,lift);
        w.y+=.594f*lift*(1.f-lift);
        placePaw(c,i,w,mix(toe,float3(.058f*s,.179f,.01f),lift),lift);
    }
    // Bend from the root to the tip. The final two links make the larger
    // sweep and the plume stays continuous even on a fully seated cat.
    for(int i=0;i<7;i++) {
        float u=float(i)/6.f;
        float3 p=c.tail[i]+(c.hip-pelvis)*(1.f-.55f*u);
        p.xz=c.hip.xz+rot(p.xz-c.hip.xz,swish*(.21f*u+.62f*u*u));
        p.y+=(.239f*abs(swish)+.133f*alert)*u*u;
        if(rest>0.f) {
            float2 up=float2(sin(c.topple),cos(c.topple));
            p=mix(p,c.hip+float3(.427f*shoulder*sin(4.36f*u),-.102f*u,-.202f-.813f*sin(1.79f*u)),rest);
            float height=c.rollY+dot(p.xy-float2(0,c.rollY),up);
            p.xy+=max(.115f-height,0.f)*up;
        }
        p.xz*=min(1.f,1.696f/max(.01f,length(p.xz)));
        c.tail[i]=p;
    }
}

// Apply the original gesture and gaze to each layer before blending the
// joints. An interrupted pounce or wash is not an ordinary standing pose.
inline Cat samplePose(float4 p,float4 motion,float4 look,float4 action,float edge,float spin,
                      float4 scroll,float4 face,float4 body,float4 detail) {
    Cat c;
    if(edge>=0.f) {
        c=animate(Stand,p.y,p.z,1.f,0.f,0.f,0.f,1.f,0.f);
        edgeArrival(c,saturate(edge));
    } else if(action.x>=0.f) c=pounceRig(saturate(action.x),p.z);
    else if(action.y>0.f) c=trickRig(int(action.y),saturate(action.z),p.z,action.w<0.f?-1.f:1.f,p.y);
    else c=animate(int(p.x),p.y,p.z,motion.x,motion.y,motion.z,motion.w,spin,look.x);
    if(any(scroll.xyz!=float3(0))) followScroll(c,scroll);
    c.turn+=look.y; c.bow+=look.z; c.tilt+=look.w;
    if(any(abs(face)+abs(body)+abs(detail)>0.f)) respond(c,face,body,detail);
    return c;
}

// One rig per frame. Read the very same joints back for contact shadows,
// hand-drawn accents, and the inspector instead of fitting them to an image.
kernel void poseRig(constant float4 *params [[buffer(0)]],device Cat &rig [[buffer(1)]],
                    device float4 *joints [[buffer(2)]],uint id [[thread_position_in_grid]]) {
    if(id!=0) return;
    float4 p=params[0], motion=params[1], prev=params[2];
    Cat c=samplePose(p,motion,params[3],params[4],params[5].x,prev.w,params[6],params[7],params[8],params[9]);
    int count=int(params[5].y);
    if(count>0) {
        // Replay only the bounded, active mix at the last transition.
        // This runs once per frame, never in the per-pixel distance field.
        Cat from;
        for(int i=0;i<count;++i) {
            int k=10+i*9;
            Cat layer=samplePose(params[k],params[k+1],params[k+2],params[k+3],params[k+4].x,params[k+4].y,
                                 params[k+5],params[k+6],params[k+7],params[k+8]);
            if(i>0) crossfade(layer,from,params[k].w);
            from=layer;
        }
        crossfade(c,from,prev.z);
    } else if(prev.x>=0.f && prev.z<1.f) {
        Cat other=animate(int(prev.x),prev.y,p.z,motion.x,motion.y,motion.z,0.f,prev.w,params[3].x);
        crossfade(c,other,prev.z);
    }
    c.quality=p.w;
    wearAccessory(c,int(params[5].z));
    rig=c;
    joints[0]=project(c.head,c);
    joints[1]=project(c.shoulder,c);
    joints[2]=project(c.hip,c);
    for(int i=0;i<7;i++) joints[3+i]=project(c.tail[i],c);
    for(int i=0;i<4;i++) {
        joints[10+4*i]=project(c.knee[i],c);
        joints[11+4*i]=project(c.hock[i],c);
        joints[12+4*i]=project(c.wrist[i],c);
        joints[13+4*i]=project(c.foot[i],c);
    }
    joints[26]=project(facePoint(float3(0,-.143f,.491f),c),c);
    joints[27]=project(facePoint(float3(0,.288f,.451f),c),c);
    joints[28]=project(facePoint(earTip(c,-1.f),c),c);
    joints[29]=project(facePoint(earTip(c,1.f),c),c);
}
kernel void kitten(texture2d<float,access::write> canvas [[texture(0)]],
                   constant Cat &c [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
    if(gid.x>=canvas.get_width()||gid.y>=canvas.get_height()) return;
    float4 rgba=0.f;
    int n=int(c.quality);
    for(int j=0;j<n;j++) {
        float2 offset=n==1?float2(.5f):n==2?float2(j==0?.268f:.732f):float2(j%2,j/2)*.5f+.25f;
        rgba+=renderSample(((float2(gid)+offset)/float(canvas.get_width())-.5f)*3.86f,c);
    }
    canvas.write(rgba/float(n),gid);
}
