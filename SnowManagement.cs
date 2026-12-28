
using System;
using TrueParallax.ModCompat;
using UnityEngine;

namespace TrueParallax;

public partial class Plugin
{

    private void RoomCamera_ChangeRoom(On.RoomCamera.orig_ChangeRoom orig, RoomCamera self, Room newRoom, int cameraPosition)
    {
        orig(self, newRoom, cameraPosition);

        try
        {
            if (!self.TryGetData(out CameraData data) || data.SpriteMaterial is not Material mat)
            {
                Plugin.Log("WARNING: Parallax material is not set up yet.", 2);
                return;
            }

            if (newRoom.snowObject == null)
                mat.DisableKeyword("LZC_SNOW_ON");

            if (RegionKitEnabled)
                ModCompat.RegionKitMod.ChangeRoom(newRoom, mat);
        }
        catch (Exception ex) { Error(ex); }
    }


    private void RoomCamera_UpdateSnowLight(On.RoomCamera.orig_UpdateSnowLight orig, RoomCamera self)
    {
        orig(self);

        try
        {
            if (!self.TryGetData(out CameraData data) || self.room is not Room room || data.SpriteMaterial is not Material mat)
            {
                Plugin.Log("WARNING: Parallax material is not set up yet.", 2);
                return;
            }

            //set shader keywords
            if (room.snowObject?.visibleSnow > 0)
                mat.EnableKeyword("LZC_SNOW_ON");
            else
                mat.DisableKeyword("LZC_SNOW_ON");
        }
        catch (Exception ex) { Error(ex); }
    }


    public static void SetSnowKeywords(Material mat, Room room)
    {
        if (room.snowObject?.visibleSnow > 0)
            mat.EnableKeyword("LZC_SNOW_ON");
        else
            mat.DisableKeyword("LZC_SNOW_ON");

        if (RegionKitEnabled && RegionKitMod.RoomHasColoredSnow(room))
            mat.EnableKeyword("LZC_REGIONKIT_COLOREDSNOW");
        else
            mat.DisableKeyword("LZC_REGIONKIT_COLOREDSNOW");
    }
}
