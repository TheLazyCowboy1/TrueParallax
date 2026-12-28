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
            if (ColoredSnowWeakRoomData.GetData(room)?.snowObject?.visibleSnow > 0)
            {
                mat.EnableKeyword("LZC_REGIONKIT_COLOREDSNOW");
                Plugin.Log("Enabled keyword LZC_REGIONKIT_COLOREDSNOW", 2);
            }
            else
            {
                mat.DisableKeyword("LZC_REGIONKIT_COLOREDSNOW");
                Plugin.Log("Disabled keyword LZC_REGIONKIT_COLOREDSNOW", 2);
            }

        }
        catch (Exception ex) { Plugin.Error(ex); }

    }

    public static void ChangeRoom(Room room, Material mat)
    {
        if (ColoredSnowWeakRoomData.GetData(room)?.snowObject == null)
        {
            mat.DisableKeyword("LZC_REGIONKIT_COLOREDSNOW");
            Plugin.Log("Disabled keyword LZC_REGIONKIT_COLOREDSNOW", 2);
        }
    }


    public static bool RoomHasColoredSnow(Room room)
    {
        return ColoredSnowWeakRoomData.GetData(room)?.snowObject?.visibleSnow > 0;
    }
}