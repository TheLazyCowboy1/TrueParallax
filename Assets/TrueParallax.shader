//Simple parallax shader by TheLazyCowboy1
//Well, it used to be simple. Then I kept "improving" it. Now it looks like this. Funny how that happens.

Shader "TheLazyCowboy1/TrueParallax"
{
	Properties 
	{
		[MainTexture] _MainTex ("Base (RGB) Trans (A)", 2D) = "white" {}
        LZC_CamPos ("CamPos", Vector) = (0.5, 0.5, 0, 0)
		_LZC_Layer2Tex ("Layer2Tex", 2D) = "black" {}
        LZC_ConvergenceScale ("ConvergenceScale", Float) = 1
        LZC_GeneralScale ("GeneralScale", Vector) = (1, 1, 0, 0)
        LZC_Warp ("Warp", Float) = 100
        LZC_MaxWarp ("MaxWarp", Vector) = (1, 1, 0, 0)
		LZC_TestNum ("TestNum", Int) = 100
        LZC_StepSize ("StepSize", Float) = 0.01
        LZC_MoveStepScale ("MoveStepScale", Vector) = (1, 1, 0, 0)
        LZC_PivotDepth ("PivotDepth", Float) = 1
        LZC_Layer30Depth ("Layer30Depth", Float) = 1
        LZC_AntiAliasingFac ("AntiAliasingFac", Float) = 0
        LZC_BackgroundNoise ("BackgroundNoise", Float) = 0
        LZC_MaxProjection ("MaxProjection", Float) = 0.05
        LZC_CreatureBackgroundTests ("CreatureBackgroundTests", Int) = 10
		LZC_DefaultLevelThickness ("DefaultLevelThickness", Int) = 5
		LZC_ProjectionMod ("ProjectionMod", Float) = 0.5
		LZC_MinObjectDepth ("MinObjectDepth", Float) = 1
		LZC_MaxDepDiff ("MaxDepDiff", Float) = 1
		LZC_LevelHeatAmount ("LevelHeatAmount", Float) = 0.25
		LZC_LevelHeatDecrease ("LevelHeatDecrease", Float) = 1
	}
	
	Category 
	{
		Tags {"Queue"="Transparent" "IgnoreProjector"="True" "RenderType"="Transparent"}
		ZWrite Off
		Blend Off
		Fog { Color(0,0,0,0) }
		Lighting Off
		Cull Off //we can turn backface culling off because we know nothing will be facing backwards

		BindChannels 
		{
			Bind "Vertex", vertex
			Bind "texcoord", texcoord
		}

		SubShader   
		{	

			//GrabPass { "_ParallaxGrabTex" } //named GrabPass does not work with SplitScreenCoop
			GrabPass { } //GrabPass to get screen data so that I can then warp it

			Pass 
			{
				
CGPROGRAM
#pragma target 4.5
#pragma vertex vert
#pragma fragment frag

#pragma multi_compile_local _ LZC_SNOW_ON
#pragma multi_compile_local _ LZC_REGIONKIT_COLOREDSNOW
#pragma multi_compile_local _ LZC_PROCESSLAYER2
#pragma multi_compile_local _ LZC_LIMITPROJECTION
#if LZC_LIMITPROJECTION || LZC_PROCESSLAYER2
	#pragma multi_compile_local _ LZC_SUPERACCURATETHICKNESS
#endif
#pragma multi_compile_local LZC_LINEARDEPTH LZC_PARABOLICDEPTH LZC_EXTREMEDEPTH LZC_INVERSEDEPTH LZC_APPROXREALDEPTH LZC_REALISTICDEPTH
#if LZC_PROCESSLAYER2
	#pragma multi_compile_local _ LZC_BUILDCREATUREBACKGROUND
	#pragma multi_compile _ COMBINEDLEVEL
#endif

#include "UnityCG.cginc"

sampler2D _MainTex;
uniform float2 _MainTex_TexelSize;

//sampler2D _LevelTex;
Texture2D<float4> _LevelTex;
uniform float2 _LevelTex_TexelSize;
Texture2D<float4> _PreLevelColorGrab;
Texture2D<float4> _SlopedTerrainMask;

#if LZC_SNOW_ON
Texture2D<float4> _SnowTex;
#endif
#if LZC_REGIONKIT_COLOREDSNOW
Texture2D<float4> _RKColoredSnowTex;
#endif

#if LZC_PROCESSLAYER2
//sampler2D _LZC_Layer2Tex;
Texture2D<float4> _LZC_Layer2Tex;
uniform float LZC_StepSize;
#endif

#if LZC_PROCESSLAYER2
RWTexture2D<float4> _LZC_LevelTex : register(u1);
#else
RWTexture2D<float> _LZC_LevelTex : register(u1);
#endif

uniform float4 _spriteRect;
uniform float2 _screenSize;
uniform float _rimFix;
float4 addFloat2(float4 a, float2 b) { return float4(a.xy + b, a.zw + b); }
static float4 fixedSpriteRect = addFloat2(_spriteRect, 0.5f * _rimFix * (_spriteRect.zw - _spriteRect.xy) * _LevelTex_TexelSize);

uniform float LZC_Layer30Depth;

#if LZC_PROCESSLAYER2 && COMBINEDLEVEL
Texture2D<float4> _OrigLevelTex;
uniform int LZC_DefaultLevelThickness;
#endif


#if LZC_REALISTICDEPTH
uniform float LZC_Warp;
static float realisticDepthMod = 6 * abs(LZC_Warp) / _screenSize.x;
#elif LZC_APPROXREALDEPTH
uniform float LZC_Warp;
static float absWarp = 0.001f*abs(LZC_Warp);
inline float depLerpCurve(float l) { return l*(2-l); }
#endif
inline float depthCurve(float d) {
#if LZC_PARABOLICDEPTH
	return d*(1.8f - 0.8f*d); //simple parabola
#elif LZC_EXTREMEDEPTH
	return d*(d*(d - 3) + 3); //much more severe, cubic curve
#elif LZC_INVERSEDEPTH
	return d*d; //squared
#elif LZC_APPROXREALDEPTH
	return lerp(d, d*(d*(d - 3) + 3), depLerpCurve(absWarp)); //lerp between LINEAR and EXTREME based on Warp = approximation of REALISTIC / depthCurve(1)
#elif LZC_REALISTICDEPTH
	return 1 - 1.0f / (d * realisticDepthMod + 1); //accurate depth projection
#else
	return d; //linear
#endif
}

inline uint depthOfPixel(float r) {
	return (r < 0.997) ? (uint(r * 255.99f) - 1) % 30 : 30;
}
inline uint terrainDep(int2 sPos) {
	return round(30 * (2 - 3 * _SlopedTerrainMask.Load(int3(sPos, 0)).r));
}

inline float addSnowR(float r, int2 lPos) {
#if LZC_SNOW_ON
	float4 snow = _SnowTex.Load(int3(lPos, 0));
    r = lerp(r, snow.x, snow.y); //for normal snow
#endif
#if LZC_REGIONKIT_COLOREDSNOW
	float4 colorSnow = _RKColoredSnowTex.Load(int3(lPos, 0));
	if (colorSnow.y * 40 >= 9.0) //what a mess
		r = colorSnow.x;
#endif
	return r;
}
inline float sampleLevelR(int2 lPos) {
	return addSnowR(_LevelTex.Load(int3(lPos, 0)).r, lPos);
} 

#if LZC_PROCESSLAYER2 || LZC_BUILDCREATUREBACKGROUND
static float2 levelSizeMod = (_spriteRect.zw - _spriteRect.xy) * _LevelTex_TexelSize * _screenSize;
static float2 invLevelSizeMod = 1 / levelSizeMod;
static float2 levelOffset = fixedSpriteRect.xy * _screenSize;

int2 sPosToLPos(int2 sPos) {
	return (sPos - levelOffset + 0.5) * invLevelSizeMod;
}
int2 lPosToSPos(int2 lPos)
{
	return ceil(lPos * levelSizeMod + levelOffset - 0.5);
}
int2 offsetPos(int2 sPos, int2 offset) {
	return lPosToSPos(sPosToLPos(sPos) + offset);
}
#endif

#if LZC_BUILDCREATUREBACKGROUND
inline int depthOfTexel(int2 sPos) {
	float4 c = _PreLevelColorGrab.Load(int3(sPos, 0));
	if (c.r > 1.0f / 255.0f || c.g > 0 || c.b > 0) {
		return 5;
	}
	c = _LZC_LevelTex[sPos];
	if (c.b >= 128.0f / 255.0f) { //slugcat hands
		return 5;
	}
	return depthOfPixel(sampleLevelR(sPosToLPos(sPos)));
}

uniform int LZC_CreatureBackgroundTests;

	#if COMBINEDLEVEL
	uniform float LZC_ProjectionMod;
	uniform float LZC_MinObjectDepth;
	uniform float LZC_MaxDepDiff;
	#endif

#define dirCount 2
//#define NONLINEARTESTS
#include "BackgroundBuilder.cginc"

#elif LZC_PROCESSLAYER2
#include "DirectionDefinitions.cginc"
#endif

//returns g and b channels
inline float2 packBits(uint4 backColInts, int critBkg = 0) {
	return float2(
		(backColInts.y | ((backColInts.x & 7) << 5)), //bottom 3 bits +5
		(backColInts.z | ((backColInts.x & 24) << 2) | (critBkg << 7)) //top 2 bits +2 //24 = 0b11000
		) / 255.0f;
}

struct v2f {
    float4  pos : SV_POSITION;
    //float2  uv : TEXCOORD0;
	float2  suv : TEXCOORD0;
	float2  luv : TEXCOORD1;
};

float4 _MainTex_ST;

v2f vert (appdata_full v)
{
    v2f o;
    o.pos = UnityObjectToClipPos (v.vertex);
    //o.uv = TRANSFORM_TEX (v.texcoord, _MainTex);
	float2 uv = TRANSFORM_TEX (v.texcoord, _MainTex);
	o.suv = uv * _screenSize;
	o.luv = (uv - fixedSpriteRect.xy) / ((_spriteRect.zw - _spriteRect.xy) * _LevelTex_TexelSize);
    return o;
}

void frag (v2f i)
{
	int2 textCoord = int2(i.luv);
	float4 lev = _LevelTex.Load(int3(textCoord, 0));
	float levR = addSnowR(lev.r, textCoord);

	int2 checkPos = int2(i.suv);

	uint ld = depthOfPixel(levR);
	uint d = ld;

	bool terrainMask = false;
	uint td = terrainDep(checkPos);
	if (td < ld) {
		d = td;
		terrainMask = true;
	}

		//check creature mask, if applicable
	bool creatureMask = false;
	if (_LZC_LevelTex[checkPos].r == 1) { //check for slugcat hands
		d = 5;
		creatureMask = true;
	}
	else if (d >= 5) {
		float4 c = _PreLevelColorGrab.Load(int3(checkPos, 0));
		if (c.r > 1.0f / 255.0f || c.g > 0 || c.b > 0) {
			d = 5;
			creatureMask = true;
		}
	}

#if LZC_SUPERACCURATETHICKNESS
	float r = d / 255.0f;
#else
	float r = (d >= 30) ? 1 : depthCurve(d / 30.0f) * LZC_Layer30Depth; //store the depth AFTER the depthCurve instead, as a small optimization
#endif


#if LZC_PROCESSLAYER2

		//CREATURES
	if (creatureMask) {
	#if LZC_BUILDCREATUREBACKGROUND
		uint4 backColInts = GenerateBackground(checkPos, LZC_CreatureBackgroundTests, LZC_StepSize * 30, 0, 10);
			//pack in bytes, same as below
		_LZC_LevelTex[checkPos] = float4(r, packBits(backColInts, 1), backColInts.w / 255.0f);
	#else
		_LZC_LevelTex[checkPos] = float4(r,
			max(1, LZC_StepSize * 30) / 255.0f, //thickness = 1
			128.0f / 255.0f, //layer2 = none; creature background
			0); //distance = 0
	#endif
		return;
	}

		//TERRAIN CURVES
	if (terrainMask) {
		_LZC_LevelTex[checkPos] = float4(r,
			31 / 255.0f, //thickness = maximum, so no layer2
			0, //layer2 = not applicable
			0); //distance = 0
		return;
	}
	
		//LEVELTEXCOMBINER
	#if COMBINEDLEVEL
		float4 origLev = _OrigLevelTex.Load(int3(textCoord, 0));
		uint origDep = depthOfPixel(origLev.r);
		uint levDep = depthOfPixel(lev.r); //use level depth BEFORE snow
		if (origDep != levDep) { //LevelTexCombiner has altered this pixel's depth
		#if LZC_BUILDCREATUREBACKGROUND
			uint4 backColInts = GenerateBackground(checkPos, LZC_CreatureBackgroundTests, LZC_MinObjectDepth, LZC_ProjectionMod, LZC_MaxDepDiff);
			_LZC_LevelTex[checkPos] = float4(r, packBits(backColInts), backColInts.w / 255.0f);
		#else
			_LZC_LevelTex[checkPos] = float4(r,
				LZC_DefaultLevelThickness / 255.0f, //thickness = DefaultLevelThickness
				0, //layer2 = none
				0); //distance = 0
		#endif

			return; //don't execute anything more
		}
	#endif
	
		//DEFAULT: READ FROM PRE-MADE LAYER2TEX
	float4 backCol = _LZC_Layer2Tex.Load(int3(textCoord, 0));
	uint4 backColInts = uint4(backCol * 255.99f);

		//check if any creatures are interfering with my background
	uint dirIdx = backColInts.w >> 5;
	int lDist = backColInts.w & 31;//0b11111;
	int rDist = backColInts.x;

	fullDirDef //see DirectionDefinitions.cginc

	if (lDist > 0) { //determine if left side is obscured
		int2 lOffset = (dir[dirIdx] * lDist)/2;

		int2 lPos = offsetPos(checkPos, lOffset);
		bool lCrit = lPos.x < 0 || lPos.y < 0 || lPos.x >= int(_screenSize.x) || lPos.y >= int(_screenSize.y); //check if out of bounds
		if (!lCrit) { //check for creatures
			float4 lCritCol = _PreLevelColorGrab.Load(int3(lPos, 0));
			lCrit = lCritCol.r > 1.0f / 255.0f || lCritCol.g > 0 || lCritCol.b > 0;
		}
		if (!lCrit) { //check for slugcat hands
			lCrit = _LZC_LevelTex[lPos].b >= 128.0f / 255.0f;
		}
	#if COMBINEDLEVEL
		if (!lCrit) { //check if LevelTexCombiner is messing this pixel up
			lPos = textCoord + lOffset;
			lCrit = depthOfPixel(_LevelTex.Load(int3(lPos, 0)).r) != depthOfPixel(_OrigLevelTex.Load(int3(lPos, 0)).r); //LevelTex does not match OrigLevelTex
		}
	#endif
			//NOTE: It would be prudent to check for terrainCurve obstructions, but that is hopefully usually unnecessary
		if (lCrit) {
			lDist = 0;
				//set lDist = 0 in packed bits
			backCol.w = (dirIdx << 5) / 255.0f; //because it's packed in w, just re-pack it with lDist = 0
		}
	}

	if (rDist > 0) { //determine if right side is obscured
		int2 lOffset = -(dir[dirIdx] * rDist)/2; //"right" side is negative direction, thus the negative sign

		//copy left-side code for simplicity
		int2 lPos = offsetPos(checkPos, lOffset);
		bool lCrit = lPos.x < 0 || lPos.y < 0 || lPos.x >= int(_screenSize.x) || lPos.y >= int(_screenSize.y); //check if out of bounds
		if (!lCrit) { //check for creatures
			float4 lCritCol = _PreLevelColorGrab.Load(int3(lPos, 0));
			lCrit = lCritCol.r > 1.0f / 255.0f || lCritCol.g > 0 || lCritCol.b > 0;
		}
		if (!lCrit) { //check for slugcat hands
			lCrit = _LZC_LevelTex[lPos].b >= 128.0f / 255.0f;
		}
	#if COMBINEDLEVEL
		if (!lCrit) { //check if LevelTexCombiner is messing this pixel up
			lPos = textCoord + lOffset;
			lCrit = depthOfPixel(_LevelTex.Load(int3(lPos, 0)).r) != depthOfPixel(_OrigLevelTex.Load(int3(lPos, 0)).r); //LevelTex does not match OrigLevelTex
		}
	#endif
		if (lCrit) {
				//copying ends here
			rDist = 0;
			backColInts.x = 0; //set rDist = 0 in packed bits
		}
	}

		//OBSCURED BY CREATURES
	if (lDist <= 0 && rDist <= 0) { //can't use this background; creatures obscure it
		_LZC_LevelTex[checkPos] = float4(r,
			backCol.y, //normal thickness, but rDist = 0
			0, //no layer2
			0); //no layer2
		return;
	}
	
	_LZC_LevelTex[checkPos] = float4(r, packBits(backColInts), backCol.w);

	//BIT PACKING GUIDE:
	//layer1dep = 5, layer1thick = 5, layer2dep = 5, lDist = 5, rDist = 5, dir = 3;   total = 28
	//r = layer1dep
	//g = layer1thick, rDist(3)
	//b = layer2dep, rDist(2), critBkg
	//a = lDist, dir

	//layer2Tex: r = rDist, g = layer1thick, b = layer2dep, a = lDist, dir

#else
	_LZC_LevelTex[checkPos] = r;
#endif

}
ENDCG
				
			}
		
			Pass 
			{
				
CGPROGRAM
#pragma target 4.5
#pragma vertex vert
#pragma fragment frag

#pragma multi_compile_local _ LZC_LIMITPROJECTION
#pragma multi_compile_local _ LZC_DYNAMICOPTIMIZATION
#pragma multi_compile_local _ LZC_PROCESSLAYER2
#pragma multi_compile_local _ LZC_BACKGROUNDNOISE
#pragma multi_compile_local _ levelheat levelmelt
#pragma multi_compile_local _ LZC_WETTERRAIN
#if LZC_LIMITPROJECTION || LZC_PROCESSLAYER2
	#pragma multi_compile_local _ LZC_SUPERACCURATETHICKNESS
#endif
#if LZC_PROCESSLAYER2 || LZC_SUPERACCURATETHICKNESS
	#pragma multi_compile_local LZC_LINEARDEPTH LZC_PARABOLICDEPTH LZC_EXTREMEDEPTH LZC_INVERSEDEPTH LZC_APPROXREALDEPTH LZC_REALISTICDEPTH
	#include "DirectionDefinitions.cginc"
#endif

#include "UnityCG.cginc"

sampler2D _MainTex;
uniform float4 _MainTex_TexelSize;

#if defined(SHADER_API_PSSL)
Texture2D<float4> _GrabTexture;
#else
Texture2D<float4> _GrabTexture : register(t0);
#endif

sampler2D _NoiseTex;
uniform float4 _NoiseTex_TexelSize;

uniform float2 _LevelTex_TexelSize;

#if LZC_PROCESSLAYER2
RWTexture2D<float4> _LZC_LevelTex : register(u1);
#else
RWTexture2D<float> _LZC_LevelTex : register(u1);
#endif
//uniform float2 _LZC_LevelTex_TexelSize; //DOES NOT WORK for RWTexture2D
uniform float2 _screenSize;
uniform float4 _spriteRect;
uniform float _rimFix;
float4 addFloat2(float4 a, float2 b) { return float4(a.xy + b, a.zw + b); }
static float4 fixedSpriteRect = addFloat2(_spriteRect, 0.5f * _rimFix * (_spriteRect.zw - _spriteRect.xy) * _LevelTex_TexelSize);

uniform float2 LZC_CamPos;
uniform float2 LZC_UVOffset;
uniform float LZC_ConvergenceScale;
uniform float2 LZC_GeneralScale;
uniform float LZC_Warp;
uniform float2 LZC_MaxWarp;
uniform uint LZC_TestNum;
uniform float LZC_StepSize;
uniform float2 LZC_MoveStepScale;
uniform float LZC_PivotDepth;
uniform float LZC_Layer30Depth;
uniform float LZC_AntiAliasingFac;
#if LZC_BACKGROUNDNOISE
uniform float LZC_BackgroundNoise;
#endif
#if LZC_LIMITPROJECTION
uniform float LZC_MaxProjection;
#endif

#if levelheat || levelmelt
uniform float _RAIN;
uniform float LZC_LevelHeatAmount;
uniform float LZC_LevelHeatDecrease;
#elif LZC_WETTERRAIN
uniform float _RAIN;
#endif
#if LZC_WETTERRAIN
uniform float _waterLevel;
#endif

#if LZC_PROCESSLAYER2
static float2 levelSizeMod = (_spriteRect.zw - _spriteRect.xy) * _LevelTex_TexelSize * _screenSize;
static float2 invLevelSizeMod = 1 / levelSizeMod;
static float2 levelOffset = fixedSpriteRect.xy * _screenSize;

int2 sPosToLPos(int2 sPos) {
	return (sPos - levelOffset + 0.5) * invLevelSizeMod;
}
int2 lPosToSPos(int2 lPos)
{
	return ceil(lPos * levelSizeMod + levelOffset - 0.5);
}
int2 offsetPos(int2 sPos, int2 offset) {
	return lPosToSPos(sPosToLPos(sPos) + offset);
}
#endif

#if LZC_REALISTICDEPTH
static float realisticDepthMod = 6 * abs(LZC_Warp) / _screenSize.x;
#elif LZC_APPROXREALDEPTH
static float absWarp = 0.001f*abs(LZC_Warp);
inline float depLerpCurve(float l) { return l*(2-l); }
#endif
inline float depthCurve(float d) {
#if LZC_PARABOLICDEPTH
	#if LZC_SUPERACCURATETHICKNESS
	if (d >= 1.125f) { return 1.0125f; } //don't let depth curve go back down
	#endif
	return d*(1.8f - 0.8f*d); //simple parabola
#elif LZC_EXTREMEDEPTH
	return d*(d*(d - 3) + 3); //much more severe, cubic curve
#elif LZC_INVERSEDEPTH
	return d*d; //squared
#elif LZC_APPROXREALDEPTH
	return lerp(d, d*(d*(d - 3) + 3), depLerpCurve(absWarp)); //lerp between LINEAR and EXTREME based on Warp = approximation of REALISTIC / depthCurve(1)
#elif LZC_REALISTICDEPTH
	return 1 - 1.0f / (d * realisticDepthMod + 1); //accurate depth projection
#else
	return d; //linear
#endif
}


struct v2f {
    float4  pos : SV_POSITION;
	float2  nuv : TEXCOORD0;
	float2  suv : TEXCOORD1;
	float2  posCamDiff : TEXCOORD2;
#if LZC_DYNAMICOPTIMIZATION
	float2  estTests : TEXCOORD3;
#endif
#if levelheat || levelmelt || LZC_WETTERRAIN
    float2  uv : TEXCOORD4;
	float2  luv : TEXCOORD5;
#endif
};

float4 _MainTex_ST;

v2f vert (appdata_full v)
{
    v2f o;
    o.pos = UnityObjectToClipPos (v.vertex);
	float2 realUV = TRANSFORM_TEX (v.texcoord, _MainTex);

		//Apply LZC_GeneralScale
	float2 maxCenterMove = float2(0.5f, 0.5f) * (float2(1,1) - saturate(LZC_GeneralScale)); //saturate because it goes crazy outside that range
	float2 centerUV = float2(0.5f, 0.5f) + clamp(LZC_CamPos - float2(0.5f, 0.5f), -maxCenterMove, maxCenterMove);
	float2 uv = (realUV - float2(0.5f, 0.5f)) * LZC_GeneralScale + centerUV;

	o.nuv = uv * float2(16, 9);
	o.suv = floor(uv * _screenSize) + LZC_UVOffset;

		//Apply LZC_ConvergenceScale
	float absBackScale = abs(LZC_ConvergenceScale); //prevents ridiculous results when BackgroundScale is < 0, especially: -1 caused division by 0
	o.posCamDiff = (lerp(centerUV, uv, LZC_ConvergenceScale) - LZC_CamPos) / (LZC_GeneralScale * (absBackScale + 0.5f * (1 - absBackScale)));

#if LZC_DYNAMICOPTIMIZATION
	o.estTests = o.posCamDiff * LZC_MoveStepScale * LZC_TestNum;
#endif

#if levelheat || levelmelt || LZC_WETTERRAIN
	o.luv = (uv - fixedSpriteRect.xy) / (_spriteRect.zw - _spriteRect.xy); //this is actually the level uv
	o.uv = o.luv / (float2(1400, 800) * _LevelTex_TexelSize); //scale up for proper distortion effect strengths
#endif

    return o;
}

half4 frag (v2f i) : SV_Target
{

	//OPTIMIZATION

#if LZC_DYNAMICOPTIMIZATION
	float2 moveStep = i.posCamDiff;
#else
	float2 moveStep = clamp(i.posCamDiff, -LZC_MaxWarp, LZC_MaxWarp);
#endif

		//scale moveStep up to its proper size
	moveStep = moveStep * LZC_MoveStepScale; //use a global var to scale it instead
	float2 unoptimizedMoveStep = moveStep; //not changed by DYNAMICOPTIMIZATION

	uint totalTests = LZC_TestNum;
	float stepSize = LZC_StepSize;

		//Do this before scaling values! If it's done afterward, then there will be noticeable lines where totalTests change
	float noiseOffset = 0;
	if (LZC_AntiAliasingFac > 0.001f) { //allegedly, this if statement should be fast because AntiAliasingFac is a uniform var
		float noiseVal = tex2D(_NoiseTex, i.nuv).x;
		noiseOffset = LZC_AntiAliasingFac * (noiseVal - 0.2f);// * saturate((noiseVal - 0.3f) * 2);
	}

	float2 initGrabPos = i.suv - moveStep * (totalTests + noiseOffset) * LZC_PivotDepth; //start at the END and then move BACKWARDS

//LEVEL HEAT
#if levelheat || levelmelt
		//COPIED FROM LevelColor.shader, with minor modifications (notably removing all references to "red")
    fixed reverse =1;
	#if levelmelt
    reverse = -1;
	#endif //levelmelt

    float heatEffectCol = tex2D(_NoiseTex, half2(i.uv.x, i.uv.y*0.5 - _RAIN*0.123*reverse));
    heatEffectCol = 0.5 + 0.5 * sin(heatEffectCol*3.14 * 8 + i.uv.y*36.231 - _RAIN*2.63*reverse); //removed reference to red
    heatEffectCol *= 0.5 + 0.5 * sin(tex2D(_NoiseTex, half2((1.0 - i.uv.x) * 2, i.uv.y*0.5 - _RAIN*0.1862*reverse))*3.14 * 8 
                                           + i.uv.y*50.231 - _RAIN*4.75442*reverse); //removed reference to red
    heatEffectCol = 1 - heatEffectCol;
    heatEffectCol = pow(heatEffectCol, 30);

    //half4 heatTexCol = tex2D(levelTexture, float2(i.uv.x, i.uv.y + lerp(-0.01, 0.02, heatEffectCol)*i.clr.w));
	float heatOffset = _screenSize.y * lerp(-0.01, 0.02, heatEffectCol) * LZC_LevelHeatAmount;
	initGrabPos.y = initGrabPos.y + heatOffset;

	#if levelheat
		//make the distortion decrease as depth (or in this case, percentage) increases
		moveStep.y = moveStep.y - heatOffset * LZC_StepSize * LZC_LevelHeatDecrease;
	#endif
#endif

//WET TERRAIN
#if LZC_WETTERRAIN
	if (i.luv.y + fixedSpriteRect.y <= _waterLevel) { //use luv not uv for accuracy
		float ugh = 0; //does this even make a big difference? It ranges from 0 to 0.1
			//COPIED FROM LevelColor.shader
		float displace = tex2D(_NoiseTex, float2((i.uv.x * 1.5)  - ugh + _RAIN * 0.01,
                                         (i.uv.y * 0.25) - ugh + _RAIN * 0.05)   ).x;
		displace = saturate((sin((displace + i.uv.x + i.uv.y + _RAIN*0.1) * 3 * 3.14)-0.95)*20);

		initGrabPos.y = initGrabPos.y + _screenSize.y * displace*0.001;
	}
#endif

#if LZC_DYNAMICOPTIMIZATION
	float2 absTests = abs(i.estTests);
	totalTests = clamp(4, ceil(max(absTests.x, absTests.y)), LZC_TestNum);
	float optimization = (float)LZC_TestNum / (float)totalTests;
	stepSize = stepSize * optimization;
	moveStep = moveStep * optimization;

	#if LZC_PROCESSLAYER2
	float minThickness = stepSize; //otherwise, layer1 can seemingly just disappear when stepSize is high
	#endif
#endif

#if LZC_LIMITPROJECTION
	float maxXDist = max(LZC_MaxProjection, stepSize);
#endif
#if LZC_BACKGROUNDNOISE
	float bestXDist = 1;
	float bestDep = 1;
#endif
#if LZC_PROCESSLAYER2
	uint bestLayer = 1;
	float thicknessMod = LZC_Layer30Depth / 30.0f; //just to reduce multiplications slightly
#endif

	int2 bestGrabPos = int2(i.suv); //as a fallback that ideally should never be used

	float percentage = 0.0002f; //very tiny margin of error, just in case there's some weird imprecision error
	float2 grabPos = initGrabPos;// + float2(0.5f, 0.5f); //adjust coords slightly so that int2(round(grabPos)) becomes int2(grabPos)

		//LOOP

	uint c = 0;
	[loop]
	while(c <= totalTests) {

			//CALCULATE XDISTANCE

		int2 checkPos = int2(grabPos);
#if LZC_PROCESSLAYER2
		float4 lev = _LZC_LevelTex[checkPos];
		float newDepth = lev.x;
#else
		float newDepth = _LZC_LevelTex[checkPos];
#endif
#if LZC_SUPERACCURATETHICKNESS
		newDepth = newDepth * 255.0f / 30.0f;
		float realDepth = newDepth; //keep track of the value before the curve
		newDepth = newDepth >= 1 ? 1 : depthCurve(newDepth) * LZC_Layer30Depth;
#endif

		float xDistance = percentage - newDepth;

#if LZC_BACKGROUNDNOISE && (LZC_LIMITPROJECTION || LZC_PROCESSLAYER2)
		bestXDist = bestXDist + stepSize; //increment bestXDist, because we are moving AWAY from the previous position that set it
#endif

			//CHECK XDISTANCE

#if LZC_PROCESSLAYER2 && LZC_LIMITPROJECTION
			//THIS IS GETTING CRAZY

		if (xDistance >= 0) {
	#if LZC_SUPERACCURATETHICKNESS
			uint tempThick = uint(lev.y * 255.99f) & 31;
			float thickness = tempThick >= 30 ? 1.1f : depthCurve(realDepth + tempThick/30.0f) * LZC_Layer30Depth - newDepth;
	#else
			float thickness = (uint(lev.y * 255.99f) & 31) * thicknessMod;
	#endif
	#if LZC_DYNAMICOPTIMIZATION
			thickness = max(thickness, minThickness);
	#endif
			if (xDistance < thickness) {
				bestGrabPos = checkPos;
				bestLayer = 1;
	#if LZC_BACKGROUNDNOISE
				bestXDist = xDistance;
				bestDep = newDepth;
	#endif
				break;
			}
			uint l2DepInt = uint(lev.z * 255.99f) & 31;
			if (l2DepInt > 0) { //0 means that there is no layer2 for this texel
				newDepth = l2DepInt >= 30
					? 1
					: depthCurve(l2DepInt / 30.0f) * LZC_Layer30Depth;
				xDistance = percentage - newDepth;
				if (xDistance >= 0) {
	#if LZC_SUPERACCURATETHICKNESS
					if (percentage < depthCurve(l2DepInt / 30.0f + maxXDist) * LZC_Layer30Depth) {
	#else
					if (xDistance < maxXDist) {
	#endif
						bestGrabPos = checkPos;
						bestLayer = 2;
	#if LZC_BACKGROUNDNOISE
						bestXDist = xDistance;
						bestDep = newDepth;
	#endif
						break;
					}
				}
				else {
					bestGrabPos = checkPos;
					bestLayer = 2;
	#if LZC_BACKGROUNDNOISE
					bestXDist = 0;
					bestDep = newDepth;
	#endif
				}
			}
		}
		else {
			bestGrabPos = checkPos;
			bestLayer = 1;
	#if LZC_BACKGROUNDNOISE
			bestXDist = 0;
			bestDep = newDepth;
	#endif
		}

#elif LZC_PROCESSLAYER2
			//BASICALLY LIMITPROJECTION EXCEPT IT USES THICKNESS INSTEAD OF MAXXDIST

		if (xDistance >= 0) {
	#if LZC_SUPERACCURATETHICKNESS
			uint tempThick = uint(lev.y * 255.99f) & 31;
			float thickness = tempThick >= 30 ? 1.1f : depthCurve(realDepth + tempThick/30.0f) * LZC_Layer30Depth - newDepth;
	#else
			float thickness = (uint(lev.y * 255.99f) & 31) * thicknessMod;
	#endif
	#if LZC_DYNAMICOPTIMIZATION
			thickness = max(thickness, minThickness);
	#endif
			if (xDistance < thickness) {
				bestGrabPos = checkPos;
				//bestLayer = 1; //in this implementation, bestLayer should always be 1 here anyway
	#if LZC_BACKGROUNDNOISE
				bestXDist = xDistance;
				bestDep = newDepth;
	#endif
				break;
			}
			newDepth = (uint(lev.z * 255.99f) & 31) / 30.0f;
			newDepth = newDepth >= 1
				? 1
				: depthCurve(newDepth) * LZC_Layer30Depth;
			xDistance = percentage - newDepth;
			if (newDepth > 0 && xDistance >= 0) {
				bestGrabPos = checkPos;
				bestLayer = 2;
	#if LZC_BACKGROUNDNOISE
				bestXDist = xDistance;
				bestDep = newDepth;
	#endif
				break;
			}
		}
		else {
			bestGrabPos = checkPos;
			//bestLayer = 1; //in this implementation, bestLayer should always be 1 here anyway
	#if LZC_BACKGROUNDNOISE
			bestXDist = 0;
			bestDep = newDepth;
	#endif
		}

#elif LZC_LIMITPROJECTION
			//HAS A LITTLE EXTRA LOGIC

		if (xDistance >= 0) {
	#if LZC_SUPERACCURATETHICKNESS
			if (percentage < depthCurve(realDepth + maxXDist) * LZC_Layer30Depth) {
	#else
			if (xDistance < maxXDist) {
	#endif
				bestGrabPos = checkPos;
	#if LZC_BACKGROUNDNOISE
				bestXDist = xDistance;
				bestDep = newDepth;
	#endif
				break; //we found it! don't run any more code, ideally
			}
		}
		else {
			bestGrabPos = checkPos;
	#if LZC_BACKGROUNDNOISE
			bestXDist = 0;
			bestDep = newDepth;
	#endif
		}

#else
		//OBVIOUSLY WAY SIMPLER

		if (xDistance >= 0) {
			bestGrabPos = checkPos;
	#if LZC_BACKGROUNDNOISE
			bestXDist = xDistance;
			bestDep = newDepth;
	#endif
			break;
		}
#endif

			//manually increment counters
		grabPos = grabPos + moveStep;
		percentage = percentage + stepSize;
		c = c + 1;
	}



	//FINALIZE COLOR

#if LZC_PROCESSLAYER2
		//INTERPRET LAYER2

	half4 finalCol;
	if (bestLayer > 1) {
		uint4 lev = uint4(_LZC_LevelTex.Load(int3(bestGrabPos, 0)) * 255.99f);
		uint d = lev.w >> 5;
		int lDist = lev.w & 31; //0b11111;
		int rDist = (lev.y >> 5) | ((lev.z & 96) >> 2); //96 = 0b01100000

		fullDirDef //see DirectionDefinitions.cginc

		int2 lOff = (dir[d] * lDist)/2;
		int2 rOff = -(dir[d] * rDist)/2;
		bool critBkg = (lev.z >> 7) > 0;
		int2 lPos = critBkg ? (bestGrabPos + lOff) : offsetPos(bestGrabPos, lOff);
		int2 rPos = critBkg ? (bestGrabPos + rOff) : offsetPos(bestGrabPos, rOff);

		if (lDist > 0 && rDist > 0) { //both are usable, so lerp between the two colors
			float4 lCol = _GrabTexture.Load(int3(lPos, 0));
			float4 rCol = _GrabTexture.Load(int3(rPos, 0));
			float totalDist = lDist + rDist;
			finalCol = (lCol * rDist + rCol * lDist) / totalDist;//lerp(lCol, rCol, lDist / float(lDist + rDist));
		}
		else {
			int dist3 = 0; //for the noise stuff below
			if (lDist > 0) { //left is good
				finalCol = _GrabTexture.Load(int3(lPos, 0)); //so just use left side
				dist3 = lDist;
			}
			else { //right is good
				finalCol = _GrabTexture.Load(int3(rPos, 0)); //so just use right side
				dist3 = rDist;
			}
		#if LZC_BACKGROUNDNOISE
			if (bestXDist <= stepSize) { //change how the noise is applied
				bestXDist = dist3 / LZC_Warp; //noise severity = how far away from pixel
				c = 0; //act like it's LIMITPROJECTION
			}
		#endif
		}
	}
	else {
		finalCol = _GrabTexture.Load(int3(bestGrabPos, 0));
	}

#else
	half4 finalCol = _GrabTexture.Load(int3(bestGrabPos, 0));
#endif

#if !LZC_BACKGROUNDNOISE
	return finalCol;
#else

		//APPLY FINAL NOISE

	if (bestXDist <= stepSize || bestDep >= 1) { //it's close enough; don't add noise. Also don't add noise to the sky
		return finalCol;
	}

	float2 noisePoint;
#if LZC_LIMITPROJECTION || LZC_PROCESSLAYER2
	if (c > totalTests) { //loop did NOT break
		noisePoint = (initGrabPos //start at starting pos
			+ unoptimizedMoveStep * LZC_TestNum * bestDep) //go "bestDep" of the way towards the ending pos
			/ _screenSize; //convert from texel coordinates to uv
	}
	else
#endif
		//logic if the loop DID break. This is always used if we're not using LIMITPROJECTION
	noisePoint = (bestGrabPos //start at grabPos
		+ float2(bestXDist, bestXDist) * LZC_Warp*0.3f) //fixed offset based on bestXDist and Warp; *0.3f because I think it'll look better
		/ _screenSize; //convert from texel coordinates to uv

	float noiseVal2 = tex2Dlod(_NoiseTex, float4((noisePoint - _spriteRect.xy) * float2(8.889f, 5), 0, 0)); //subtract spriteRect.xy so that noise doesn't appear to move when the screen is moving

	float curBrightness = finalCol.r * 0.299f + finalCol.g * 0.587f + finalCol.b * 0.114f;
	half add = bestXDist * LZC_BackgroundNoise * (noiseVal2 - 0.5f) * (curBrightness + 0.3f); //more noise if pixel is already brighter
	finalCol.x += add;
	finalCol.y += add;
	finalCol.z += add;
	return finalCol;
#endif

}
ENDCG
				
			}
		} 
	}
}