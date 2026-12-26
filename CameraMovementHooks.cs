using Mono.Unix.Native;
using MonoMod.Cil;
using RWCustom;
using System;
using System.Linq;
using UnityEngine;

namespace TrueParallax;

public partial class Plugin
{
    public static RoomCamera CurrentlyRenderingCamera;
    #region Hooks
    private void RoomCamera_DrawUpdate(On.RoomCamera.orig_DrawUpdate orig, RoomCamera self, float timeStacker, float timeSpeed)
    {
        RoomCameraGeneralDrawUpdate(() => orig(self, timeStacker, timeSpeed), self, timeStacker, timeSpeed);
    }
    private void RoomCamera_PausedDrawUpdate(On.RoomCamera.orig_PausedDrawUpdate orig, RoomCamera self, float timeStacker, float timeSpeed)
    {
        RoomCameraGeneralDrawUpdate(() => orig(self, timeStacker, timeSpeed), self, timeStacker, timeSpeed, true);
    }
    private void RoomCameraGeneralDrawUpdate(Action orig, RoomCamera self, float timeStacker, float timeSpeed, bool paused = false)
    {
        try
        {
            CurrentlyRenderingCamera = self;

            SetupScreenLevelTex(); //just in case something happened to it

            if (self.TryGetData(out CameraData data))
            {
                bool inactive = data.Inactive;
                //add back the parallax sprite if it was removed for some reason
                if (inactive && !ParallaxShouldBeInactive(data))
                {
                    FContainer container = self.ReturnFContainer(PARALLAXCONTAINER);
                    if (container == null)
                        Error("Parallax container is null for camera# " + self.cameraNumber);
                    else
                    {
                        container.AddChildAtIndex(data.sprite, 0);
                        Log("Re-added parallax sprite to container.", 2);
                    }
                }
                //remove the parallax sprite if it shouldn't be there; basically just for ending cutscenes
                else if (data.sprite != null && !inactive && ParallaxShouldBeInactive(data))
                {
                    data.sprite.RemoveFromContainer();
                    Log("Removed parallax sprite from container.", 2);
                }

                if (Options.DynamicAdjustmentThreshold > 0)
                    data.UpdateDeltaTime();

            }

        }
        catch (Exception ex) { Error(ex); }

        UpdateDrawCamPos(self, paused ? 0.5f : timeStacker);

        //run orig
        BackgroundHooks_RoomCamera_DrawUpdate(orig, self, timeStacker, timeSpeed);

        //layer 2 setup
        try
        {
            if (Options.TwoLayers && self.TryGetData(out CameraData data) && data.layer2Dirty && self.GetRoom() != null)
            {
                data.layer2Textures.Resize(Options.CachedRenderTextures); //ensure it's the right size

                RenderTexture tex = data.layer2Textures.GetOrCreateTexture();
                data.SpriteMaterial?.SetTexture(ShadPropLayer2Tex, tex);

                data.layer2Dirty = false;
            }
        }
        catch (Exception ex) { Error(ex); }

        SetCamPos(self);

        UpdateAfterParallaxContainer(self);
    }

    private void RoomCamera_Update(On.RoomCamera.orig_Update orig, RoomCamera self)
    {
        orig(self);

        UpdateCamPos(self);
    }

    /// <summary>
    /// Used to get camera pos before it gets floored, for smooth camera movement
    /// </summary>
    private void IL_RoomCamera_DrawUpdate(ILContext il)
    {
        try
        {
            ILCursor c = new(il);

            static bool findFunc(Mono.Cecil.Cil.Instruction x) => x.MatchCall(typeof(Mathf).GetMethod(nameof(Mathf.Floor)));
            if (!c.TryGotoNext(MoveType.Before, findFunc))
            {
                Error("Could not find first Floor function in RoomCamera.DrawUpdate!");
                return;
            }

            static float emitFunc1(float x, RoomCamera self)
            {
                if (self.TryGetData(out CameraData data))
                    data.UnflooredCameraPos.x = x;
                if (!Options.EveryOtherPixel)
                    return x;
                return Mathf.Floor(x * 0.5f + 0.5f) * 2;
            }
            c.Emit(Mono.Cecil.Cil.OpCodes.Ldarg_0);
            c.EmitDelegate(emitFunc1);

            c.Index += 2; //move after Floor

            if (!c.TryGotoNext(MoveType.Before, findFunc))
            {
                Error("Could not find second Floor function in RoomCamera.DrawUpdate!");
                return;
            }

            static float emitFunc2(float y, RoomCamera self)
            {
                if (self.TryGetData(out CameraData data))
                {
                    data.UnflooredCameraPos.y = y;
                    CalcCurrentUVOffset(data);
                }

                if (Options.EveryOtherPixel)
                {
                    return Mathf.Floor(y * 0.5f + 0.5f) * 2;
                }
                return y;
            }
            c.Emit(Mono.Cecil.Cil.OpCodes.Ldarg_0);
            c.EmitDelegate(emitFunc2);
        }
        catch (Exception ex) { Error(ex); }
    }
    #endregion

    #region Calculations

    private static void CalcCurrentUVOffset(CameraData data)
    {
        if (!Options.FractionalCameraMovement || data == null)
            return;

        Vector2 properDrawPos = data.UnflooredCameraPos;
        float stepSize = Options.EveryOtherPixel ? 2 : 1;
        float offset = Options.EveryOtherPixel ? 0.5f : 0;
        Vector2 currentPos = new(Mathf.Floor(properDrawPos.x / stepSize + offset) * stepSize, Mathf.Floor(properDrawPos.y / stepSize + offset) * stepSize);
        Vector2 unscaledUVOffset = properDrawPos - currentPos;

        Vector2 half = new(0.5f, 0.5f);
        float scale = data.camera.SpriteLayers[0].scale;
        data.CurrentUVOffset = (unscaledUVOffset - half) * scale + half; //scale around 0.5

        if (Options.FixBackgroundJitter)
            data.BackgroundFixOffset.Set(Mathf.Floor((unscaledUVOffset.x + 0.5f)), Mathf.Floor(unscaledUVOffset.y + 0.5f));
}

public static bool ParallaxShouldBeInactive(CameraData data)
    => data.camera.voidSeaMode || data.camera.freeMoveRect != null || (!Options.SplitscreenParallax && data.camera.cameraNumber > 0);

    public static Vector2? GetCritPos(RoomCamera self, CameraData data, bool updateOffset = false, float moveSpeed = 0)
    {
        Vector2? critPos = null;

        //Follow creatures
        var crit = self.followAbstractCreature?.realizedCreature;
        if (crit != null)
        {
            critPos = (crit.inShortcut ? self.game.shortcuts.OnScreenPositionOfInShortCutCreature(self.GetRoom(), crit) : crit.mainBodyChunk.pos);
        }

        //Update offset
        if (updateOffset && Options.CameraInputOffset != 0)
        {
            bool readInput = false;
            if (critPos != null)
            {
                //inch offset toward 0
                moveSpeed *= 0.75f; //make it slower; it's too fast
                data.critFollowOffset = LerpAndTick(data.critFollowOffset, Vector2.zero, moveSpeed, moveSpeed * 0.01f);

                //offset by player input
                var input = (crit as Player)?.input[0] ?? crit.inputWithDiagonals;
                if (input != null)
                {
                    data.critFollowOffset = Vector2.ClampMagnitude(data.critFollowOffset + input.Value.analogueDir * Options.CameraInputOffset * moveSpeed, Options.CameraInputOffset);
                    readInput = true;
                }
            }
            if (!readInput) data.critFollowOffset.Set(0, 0);
        }

        return critPos;
    }
    private static Rect GetRoomCameraArea(RoomCamera self)
    {
        Room room = self.GetRoom();
        if (room == null)
            return new(-100000, -100000, 200000, 200000);

        Vector2 min = new(), max = new();
        foreach (Vector2 pos in room.cameraPositions)
        {
            if (pos.x > 20000 || pos.y > 20000) continue; //phony cam position
            min.x = Mathf.Min(min.x, pos.x);
            min.y = Mathf.Min(min.y, pos.y);
            max.x = Mathf.Max(max.x, pos.x);
            max.y = Mathf.Max(max.y, pos.y);
        }
        max += new Vector2(1400, 800);// - self.sSize / self.SpriteLayers[0].scale; //camera zoom stuff; don't worry about ittttt

        return Rect.MinMaxRect(min.x, min.y, max.x, max.y);
    }
    //Determines what the CamPos should be
    public static void UpdateCamPos(RoomCamera self, float moveMod = 1)
    {
        try
        {
            if (!self.TryGetData(out CameraData data)) return;


            float moveSpeed = Options.CameraMoveSpeed * moveMod;

            Vector2 pos = new(0.5f, 0.5f);
            bool alwaysMove = false;


            Options.ScreenCameraType screenCam = Options.CurrentScreenCamera;
            if (screenCam == Options.ScreenCameraType.SBCamera)
            {
                pos = ModCompat.SBCameraScrollMod.GetSBPlayerPos(self);
                if (pos == new Vector2(-1, -1))
                {
                    //SBCamera currently isn't working, so fall back to the default camera type instead
                    screenCam = Options.DefaultScreenCamera;
                    pos = new(0.5f, 0.5f);
                }
            }

            if (screenCam == Options.ScreenCameraType.RoomCamPos)
            {
                alwaysMove = true;

                Rect camArea = Plugin.SBCameraScrollEnabled ? ModCompat.SBCameraScrollMod.GetRoomRect(self.GetRoom().abstractRoom) : GetRoomCameraArea(self);
                camArea.size -= self.sSize;// / self.SpriteLayers[0].scale;
                float halfInvZoom = 0.5f * (1.0f / self.SpriteLayers[0].scale - 1); //crazy SBCameraScroll zoom calculation
                Vector2 sSizeIncrease = self.sSize * halfInvZoom;
                camArea.min += sSizeIncrease;
                camArea.max -= sSizeIncrease;
                camArea.height -= Plugin.SBCameraScrollEnabled ? ModCompat.SBCameraScrollMod.YBorderSize() : 18f;

                if (camArea.width < 10 || camArea.height < 10) //not a suitable area
                    pos = new(0.5f, 0.5f);
                else
                {
                    pos = (self.pos - camArea.min) / (camArea.size);

                    //X vs Y SPEED ADJUSTMENTS

                    if (Options.OverrideSBCamera == Options.SBCameraType.Custom)
                    {
                        camArea.width += self.sSize.x - Options.CustomCameraXBorder * 2;
                        camArea.height += self.sSize.y - Options.CustomCameraYBorder * 2;
                    }
                    else
                    {
                        float expand = Options.InflateSBCameraFac * data.totalWarp * data.EffectiveDepthMod();
                        camArea.width += expand;
                        camArea.height += expand * self.sSize.y / self.sSize.x;
                    }
                    camArea.height *= self.sSize.x / self.sSize.y;

                    if (camArea.width > camArea.height * Options.MaxXYSpeedDifference) //correct for excessive y speed
                    {
                        pos.y = (pos.y - 0.5f) * camArea.height * Options.MaxXYSpeedDifference / camArea.width + 0.5f;
                    }
                    else if (camArea.height > camArea.width * Options.MaxXYSpeedDifference) //correct for excessive x speed
                    {
                        pos.x = (pos.x - 0.5f) * camArea.width * Options.MaxXYSpeedDifference / camArea.height + 0.5f;
                    }
                }
            }
            else if (screenCam == Options.ScreenCameraType.Default) //calculate player on-screen position
            {
                Vector2? critPos = GetCritPos(self, data, true, moveSpeed);
                if (critPos != null)
                {
                    pos = (critPos.Value - self.pos + data.critFollowOffset) / self.sSize;
                }
            }

            //multiply by scale to accomodate SBCameraScroll's zoom feature
            Vector2 half = new(0.5f, 0.5f);
            pos = (pos - half) * self.SpriteLayers[0].scale + half;

            //Mouse movement
            if (Options.MouseSensitivity > 0)
            {
                try
                {
                    float mouseSpeed = moveSpeed * 0.4f; //move much slower
                    //inch offset toward 0
                    if (!Options.PermanentMouseOffset)
                        data.mouseOffset = LerpAndTick(data.mouseOffset, Vector2.zero, mouseSpeed, mouseSpeed * 0.01f);

                    float mouseX = Input.GetAxis("Mouse X") * 0.2f;
                    if (mouseX != 0f)
                    {
                        data.mouseOffset.x += Options.MouseSensitivity * Mathf.Clamp(mouseX, -5, 5) * mouseSpeed; //clamp just for sanity
                    }

                    float mouseY = Input.GetAxis("Mouse Y") * 0.2f;
                    if (mouseY != 0f)
                    {
                        data.mouseOffset.y += Options.MouseSensitivity * Mathf.Clamp(mouseY, -5, 5) * mouseSpeed;
                    }

                    pos += data.mouseOffset;
                    //pos += LerpAndTick(data.CamPos, pos + data.mouseOffset, moveSpeed, moveSpeed * 0.01f) - data.CamPos;
                }
                catch { }
            }

            pos.Set(Mathf.Clamp01(pos.x), Mathf.Clamp01(pos.y)); //clamp 0 to 1

            Vector2 derivSmoothCurve = new(1, 1);
            if (Options.CameraMotionCurve != 0) //apply smoothing curve
            {
                derivSmoothCurve.Set(DerivSmoothCurve(pos.x, Options.CameraMotionCurve), DerivSmoothCurve(pos.y, Options.CameraMotionCurve));
                pos.Set(SmoothCurve(pos.x, Options.CameraMotionCurve), SmoothCurve(pos.y, Options.CameraMotionCurve));
                derivSmoothCurve = (derivSmoothCurve + new Vector2(0.25f, 0.25f)) / 1.25f;
            }

            if (Options.InvertPos) //invert position
                pos = Vector2.one - pos;


            //Actually change camera position

            if (data.CamPos.x < 0 || data.CamPos.y < 0) //invalid old camPos; don't lerp with it
            {
                data.CamPos = pos;
                data.lastCamPos = pos; //also set lastCamPos, so there's no interpolation
                return;
            }

            if (screenCam == Options.ScreenCameraType.SBCamera)
            {
                if (ModCompat.SBCameraScrollMod.UpdateSBCameraPos(self, out Vector2 newPos, data.CamPos))
                {
                    data.CamPos = newPos;
                    return;
                }
            }

            if (alwaysMove) //try not lerping at all?
            {
                data.CamPos = pos;
                return;
            }

            Vector2 moveScale = derivSmoothCurve * self.sSize / self.sSize.x; //adjust for aspect ratio

            Vector2 delta = Vector2.zero;
            data.xMovement = Mathf.Abs(pos.x - data.CamPos.x) / moveScale.x > (data.xMovement ? Options.CameraStopDistance : Options.CameraStartDistance);
            if (data.xMovement)
                delta.x = LerpAndTickWithStop(data.CamPos.x, pos.x, moveSpeed, moveSpeed * 0.01f * moveScale.x, Options.CameraStopDistance * moveScale.x) - data.CamPos.x;

            data.yMovement = Mathf.Abs(pos.y - data.CamPos.y) / moveScale.y > (data.yMovement ? Options.CameraStopDistance : Options.CameraStartDistance);
            if (data.yMovement)
                delta.y = LerpAndTickWithStop(data.CamPos.y, pos.y, moveSpeed, moveSpeed * 0.01f * moveScale.y, Options.CameraStopDistance * moveScale.y) - data.CamPos.y;

            //Cap acceleration
            Vector2 maxDelta = data.CamPos - data.lastCamPos;
            maxDelta.Set(Mathf.Abs(maxDelta.x) + Mathf.Abs(Options.CameraMaxAcceleration * delta.x), Mathf.Abs(maxDelta.y) + Mathf.Abs(Options.CameraMaxAcceleration * delta.y));
            delta.Set(Mathf.Clamp(delta.x, -maxDelta.x, maxDelta.x), Mathf.Clamp(delta.y, -maxDelta.y, maxDelta.y));

            data.CamPos = data.CamPos + delta;

        }
        catch (Exception ex) { Error(ex); }
    }
    public static float LerpAndTickWithStop(float a, float b, float lerp, float tick, float stop)
    {
        float dif = b - a;
        if (Mathf.Abs(dif) <= stop)
            return a;
        b -= stop * Mathf.Sign(dif);
        return Custom.LerpAndTick(a, b, lerp, tick);
    }
    public static Vector2 LerpAndTick(Vector2 a, Vector2 b, float lerp, float tick)
    {
        //lerp
        Vector2 l = Vector2.LerpUnclamped(a, b, lerp);
        if (l == b) return l; //already there

        //tick
        Vector2 d = b - l; //desired direction
        Vector2 t = d * Mathf.Min(tick / d.magnitude, 1); //don't move more than magnitude = don't overshoot
        return l + t;
    }
    public static float SmoothCurve(float x, float s) => (x < 0 || x > 1) ? x : x*(3 - 3*s + s*x*(6 - 4*x)) / (3 - s);
    public static float DerivSmoothCurve(float x, float s) => (x < 0 || x > 1) ? 1 : 3*(1 - s + 4*s*x*(1 - x)) / (3 - s);


    public static void UpdateDrawCamPos(RoomCamera self, float timeStacker)
    {
        if (!self.TryGetData(out CameraData data)) return;
        data.drawCamPos = Vector2.Lerp(data.lastCamPos, data.CamPos, timeStacker);
    }
    public static void SetCamPos(RoomCamera self)
    {
        try
        {
            if (!self.TryGetData(out CameraData data)) return;

            if (data.needSetConstants && data.SpriteMaterial != null)
            {
                SetCameraConstants(data);
                data.needSetConstants = false;
                Log("Set up camera constants for camera#" + self.cameraNumber, 2);
            }

            Material mat = data.SpriteMaterial;

            //Background Scene stuff
            if (Options.BackDepthForScenesOnly)
            {
                bool old = data.activeBackgroundScene;
                Room room = self.GetRoom();
                data.activeBackgroundScene = room != null && room.updateList.Any(uad => uad is BackgroundScene);
                if (mat != null && old != data.activeBackgroundScene) //if it has changed
                {
                    mat.SetFloat("LZC_Layer30Depth", data.activeBackgroundScene ? 1.0f / Options.BackgroundDepth : 1);
                    mat.SetFloat("LZC_MaxProjection", data.CurrentMaxProjection);
                    Log("Updated activeBackgroundScene for camera#" + self.cameraNumber, 2);
                }
            }

            //set the CamPos in the actual material
            if (mat != null)
            {
                mat.SetVector(ShadPropCamPos, data.drawCamPos);

                if (Options.FractionalCameraMovement)
                {
                    mat.SetVector(ShadPropUVOffset, data.CurrentUVOffset);
                }

                if (Options.IsActiveDynamicZoom)
                {
                    Vector2 camDiff2 = data.drawCamPos - new Vector2(0.5f, 0.5f);
                    camDiff2 *= camDiff2;

                    float centerDistance = Mathf.Max(camDiff2.x, camDiff2.y);
                    centerDistance = 4 * Mathf.LerpUnclamped(camDiff2.x + camDiff2.y, centerDistance, centerDistance); //if centerDistance is low, make it circular rather than square
                    float centerWarpFac = Mathf.LerpUnclamped(1, centerDistance * (2 - centerDistance), Options.DynamicZoom);

                    data.currentWarp = data.totalWarp * centerWarpFac;

                    SetWarpConstants(data);
                }
                else if (Options.IsActiveCenterOptimization) //test a significant optimization (up to half) without using DynamicOptimization
                {
                    if (Options.ContinuouslyChangeWarp > 0) //silly showcase option that exists for no good reason
                    {
                        if (data.currentWarp <= 5)
                            WarpChangeGoingUp = true;
                        else if (data.currentWarp >= data.totalWarp)
                            WarpChangeGoingUp = false;

                        if (WarpChangeGoingUp)
                            data.currentWarp += Options.ContinuouslyChangeWarp;
                        else
                            data.currentWarp -= Options.ContinuouslyChangeWarp;
                    }

                    SetWarpConstants(data);
                }
            }
        }
        catch (Exception ex) { Error(ex); }
    }
    private static bool WarpChangeGoingUp = false;

    private static void UpdateAfterParallaxContainer(RoomCamera self)
    {
        try
        {
            if (!self.TryGetData(out CameraData data))
                return;

            float scale = 1 + data.currentWarp * data.EffectiveDepthMod() / self.sSize.x;
            Vector2 offset = data.CalculateWarp(new(0.5f, 0.5f));

            FContainer container = self.ReturnFContainer(AFTERPARALLAXCONTAINER);
            container.scale = scale * self.ReturnFContainer("Foreground").scale;

            if (Options.EveryOtherPixel)
                offset -= new Vector2(Mathf.Floor(data.CurrentUVOffset.x), Mathf.Floor(data.CurrentUVOffset.y));
            container.SetPosition((1 - container.scale) * 0.5f * self.sSize + offset * scale);
        }
        catch (Exception ex) { Error(ex); }
    }

    #endregion

}
