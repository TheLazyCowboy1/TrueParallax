using MonoMod.RuntimeDetour;
using RegionKit.Modules.MultiColorSnow;
using System;
using System.Security;
using System.Security.Permissions;
using UnityEngine;


#pragma warning disable CS0618

[module: UnverifiableCode]
[assembly: SecurityPermission(SecurityAction.RequestMinimum, SkipVerification = true)]

namespace TrueParallax.ModCompat;

public static class RegionKitMod
{
    public static Hook UpdateSnowLightHook = null;
    public static void ApplyHooks()
    {
        try
        {
            UpdateSnowLightHook = new((Delegate)ColoredSnowRoomCamera.UpdateSnowLight, ColoredSnowRoomCamera_UpdateSnowLight);

            Plugin.Log("Applied RegionKit hooks");
        }
        catch (Exception ex) { Plugin.Error(ex); }
    }

    public static void RemoveHooks()
    {
        UpdateSnowLightHook?.Undo();
    }

    public static void ColoredSnowRoomCamera_UpdateSnowLight(Action<RoomCamera> orig, RoomCamera cam)
    {
        orig(cam);

        try
        {
            if (!cam.TryGetData(out CameraData data) || cam.room is not Room room || data.SpriteMaterial is not Material mat)
            {
                Plugin.Log("WARNING: Parallax material is not set up yet.", 2);
                return;
            }

            //set shader keywords
            if (ColoredSnowWeakRoomData.GetData(room).snowObject?.visibleSnow > 0)
                mat.EnableKeyword("LZC_REGIONKIT_COLOREDSNOW");
            else
                mat.DisableKeyword("LZC_REGIONKIT_COLOREDSNOW");

        }
        catch (Exception ex) { Plugin.Error(ex); }

        /*
        try
        {
            if (!cam.TryGetData(out CameraData data) || cam.room is not Room room)
                return;

            //see which types of snow are active
            bool normalSnow = room.snowObject?.visibleSnow > 0;
            bool colorSnow = ColoredSnowWeakRoomData.GetData(room).snowObject?.visibleSnow > 0;

            if (colorSnow && !normalSnow)
            {
                //Replace the normalSnow tex with the colorSnow tex
                if (data.ReplacedSnowTexture == null)
                    data.ReplacedSnowTexture = Shader.GetGlobalTexture(RainWorld.ShadPropSnowTex);
                Shader.SetGlobalTexture(RainWorld.ShadPropSnowTex, ColoredSnowRoomCamera.GetData(cam).coloredSnowTexture);

                Plugin.Log("Replaced normalSnow tex with colorSnow tex", 2);
                return; //we're done; don't reset the snow tex
            }


            //reset the snow tex if needed
            if (data.ReplacedSnowTexture != null)
            {
                Shader.SetGlobalTexture(RainWorld.ShadPropSnowTex, data.ReplacedSnowTexture);
                data.ReplacedSnowTexture = null;
                Plugin.Log("Reinstated normalSnow tex (no longer replaced by colorSnow tex)", 2);
            }

            //Both types of snow????
            if (colorSnow && normalSnow)
            {
                Plugin.Error("UNIMPLEMENTED!!!!!! Both types of snow are active!");
            }

        }
        catch (Exception ex) { Plugin.Error(ex); }
        */
    }
}