package bh.platform
{
   import bh.platform.net.P2PMatch;
   import bh.platform.net.PrivateServer;
   import flash.utils.getTimer;

   public final class RankedPreview
   {
      private static var shown:Object = null;
      private static var inQueueMatch:Boolean = false;
      private static var shownAt:int = 0;
      private static var holding:Boolean = false;
      private static const SHOW_MS:int = 6000;

      public static function init() : void
      {
         Hooks.matchPreviewShown.add(onShown);
         Hooks.frameStarting.add(onFrame);
         Hooks.gameStateChanging.add(onState);
      }

      private static function onState(from:uint, to:uint) : void
      {
         if(!inQueueMatch || to != 1 || from == 1)
         {
            return;
         }
         inQueueMatch = false;
         try
         {
            var core:Object = ScreenManager.owner;
            var p:NetPacket = new NetPacket(32);
            core.sendToServer(p);
            p.DestroyPacket();
            PrivateServer.log("queue match over: back to the own queue lobby (32)");
         }
         catch(e:Error)
         {
            ErrorLog.write("queue match: back to the lobby: " + e);
         }
      }

      private static function onShown(core:Object, info:Object) : void
      {
         var q:Object = P2PMatch.queueMatch;
         P2PMatch.queueMatch = null;
         if(q == null || info == null)
         {
            return;
         }
         inQueueMatch = true;
         try
         {
            var playlist:Object = PlaylistType.gPlaylistTypesByID[uint(q.playlist)];
            var screen:Object = playlist != null && playlist == PlaylistType.PLAYLIST_RANKED1V1 ?
               ScreenManager.sScreenMatchPreviewRanked1v1 : (playlist != null && playlist == PlaylistType.PLAYLIST_RANKED2V2 ?
               ScreenManager.sScreenMatchPreviewRanked2v2 : null);
            if(screen == null)
            {
               return;
            }
            core.var_4184.SetData(!q.known,uint(q.wins),uint(q.matches) - uint(q.wins));
            info.playlistTypeID = uint(q.playlist);
            if(uint(q.seriesGames) > 0)
            {
               info.var_5316 = true;
               for each(var sp:Object in info.playerList)
               {
                  sp.var_6290 = uint(q.series[uint(sp.userID)] || 0);
               }
            }
            for each(var pl:Object in info.playerList)
            {
               if(ColorSchemeType.gColorSchemeById[pl.colorSchemeID] == null || pl.var_2883 == null ||
                  CostumeType.gCostumeById[pl.var_2883.mCostumeID] == null)
               {
                  PrivateServer.log("queue match: player " + pl.userID + " has no colour or skin the preview can show; " +
                     "the plain preview stays");
                  return;
               }
            }
            P2PMatch.uniqueColours(core);
            matchColours(core,info);
            screen.DisplayWithParams(info);
            ScreenManager.screenMatchPreview.Hide();
            var shownColours:Array = [];
            for each(var sc:Object in info.playerList)
            {
               shownColours.push(sc.userID + ":" + sc.colorSchemeID);
            }
            PrivateServer.log("queue match: preview colours " + shownColours.join(" "));
            if(screen === ScreenManager.sScreenMatchPreviewRanked1v1)
            {
               var me:uint = uint(core.var_14924);
               var them:uint = 0;
               for each(var op:Object in info.playerList)
               {
                  if(uint(op.userID) != me)
                  {
                     them = uint(op.userID);
                  }
               }
               RatingTags.preview([[screen.mPlayerPreview1.mComponentMovieClip,me],[screen.mPlayerPreview2.mComponentMovieClip,them]]);
               RatingExtras.series(q,me,them);
            }
            else
            {
               var mine:uint = uint(core.var_14924);
               var myTeam:Object = null;
               var order:Array = [];
               for each(var p2:Object in info.playerList)
               {
                  if(uint(p2.userID) == mine)
                  {
                     myTeam = p2.team;
                     order.push(mine);
                  }
               }
               for each(var p3:Object in info.playerList)
               {
                  if(uint(p3.userID) != mine && p3.team == myTeam)
                  {
                     order.push(uint(p3.userID));
                  }
               }
               for each(var p4:Object in info.playerList)
               {
                  if(uint(p4.userID) != mine && p4.team != myTeam)
                  {
                     order.push(uint(p4.userID));
                  }
               }
               var previews:Array = [screen.mPlayerPreview1,screen.mPlayerPreview2,screen.mPlayerPreview3,screen.mPlayerPreview4];
               var tagged:Array = [];
               for(var oi:int = 0; oi < order.length && oi < 4; oi++)
               {
                  tagged.push([previews[oi].mComponentMovieClip,order[oi]]);
               }
               RatingTags.preview(tagged);
            }
            shown = screen;
            shownAt = getTimer();
            holding = true;
            core.var_2723.method_2989();
            PrivateServer.log("queue match: the ranked preview (" + (q.known ? q.wins + " of " + q.matches + " won before" :
               "no history") + (uint(q.seriesGames) > 0 ? ", rematch series " + JSON.stringify(q.series) : "") + ")");
         }
         catch(e:Error)
         {
            ErrorLog.write("ranked preview: " + e + " " + e.getStackTrace());
         }
      }

      private static function matchColours(core:Object, info:Object) : void
      {
         var legends:Object = core.mEntities;
         for each(var row:Object in info.playerList)
         {
            for(var i:int = 0; i < int(legends.length); i++)
            {
               var p:Object = legends[i];
               if(uint(p.var_14924) == uint(row.userID) && p.mColorScheme != null &&
                  uint(p.mColorScheme.mColorSchemeID) != uint(row.colorSchemeID))
               {
                  PrivateServer.log("queue match: player " + row.userID + "'s preview colour " + row.colorSchemeID +
                     " -> " + p.mColorScheme.mColorSchemeID + " (the match's)");
                  row.colorSchemeID = uint(p.mColorScheme.mColorSchemeID);
               }
            }
         }
      }

      private static function onFrame() : void
      {
         if(shown == null)
         {
            return;
         }
         try
         {
            var core:Object = ScreenManager.owner;
            if(holding && getTimer() - shownAt >= SHOW_MS)
            {
               holding = false;
               core.var_2723.method_2533();
            }
            if(core != null && !holding && uint(core.mDisplayMatchPreviewTimeStamp) == 0)
            {
               if(shown.isActive)
               {
                  shown.Hide();
               }
               shown = null;
               RatingTags.previewGone();
            }
         }
         catch(e:Error)
         {
            shown = null;
            RatingTags.previewGone();
         }
      }
   }
}
