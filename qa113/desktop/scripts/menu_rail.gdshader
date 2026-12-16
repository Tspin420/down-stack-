shader_type canvas_item;
render_mode unshaded;
uniform vec2 surface_size;
uniform vec3 accent=vec3(0.20,1.0,0.53);
uniform float focus=0.0;
uniform float sweep=-1.0;
uniform bool compact=false;
float sd(vec2 p,vec2 halfsize,float cut){
    vec2 q=abs(p)-halfsize;
    float box=length(max(q,vec2(0.0)))+min(max(q.x,q.y),0.0);
    return max(box,(p.x+p.y-halfsize.x-halfsize.y+cut)*0.70710678);
}
void fragment(){
    vec2 pixels=UV*(surface_size+vec2(24.0))-vec2(12.0);
    vec2 p=pixels-0.5*surface_size;
    float d=sd(p,surface_size*0.5,compact?7.0:17.0);
    float aa=clamp(fwidth(d),0.45,1.45);
    float body=1.0-smoothstep(-aa,aa,d);
    float u=clamp(pixels.x/surface_size.x,0.0,1.0);
    float v=clamp(pixels.y/surface_size.y,0.0,1.0);
    float delta=(u-sweep)/0.088;
    float wave=exp(-delta*delta)*focus;
    float start=(1.0-smoothstep(0.0,0.27,u));
    float bottom=smoothstep(0.87,0.98,v);
    float side=1.0-smoothstep(0.002,0.015,u);
    float energy=min(1.0,side+bottom*(0.87-0.69*u)+0.09*start);
    vec3 edge=mix(vec3(0.15,0.23,0.29),accent,0.16+focus*0.78);
    vec3 front=vec3(0.025,0.044,0.060)+(1.0-v)*vec3(0.008,0.012,0.014);
    front+=accent*(0.011+focus*(0.035+0.104*start+0.021*bottom));
    float core=1.0-smoothstep(0.1,1.05+aa,abs(d+0.75));
    front=mix(front,edge*(0.42+focus*(0.19+0.57*energy))+wave*vec3(0.42),core);
    float foot=max(d,0.0);
    float spread=(0.24*exp(-foot*0.68)+0.06*exp(-foot*0.21))*(0.23+energy)*(0.24+0.76*focus);
    float outside_alpha=spread*(1.0-body);
    float a=body+outside_alpha;
    vec3 color=(front*body+accent*outside_alpha)/(a+0.00001);
    COLOR=vec4(color,a);
}
