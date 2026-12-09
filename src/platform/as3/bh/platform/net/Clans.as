package bh.platform.net
{
   import bh.platform.Hooks;
   import flash.display.DisplayObject;
   import flash.display.DisplayObjectContainer;
   import flash.text.TextField;
   import flash.text.TextFormat;
   import flash.text.TextFormatAlign;
   import flash.utils.setTimeout;

   public final class Clans
   {
      public static const CREATE:int = 100;
      public static const HISTORY:int = 11092;

      private static var registered:Boolean = false;

      public function Clans()
      {
      }

      public static function register() : void
      {
         if(registered)
         {
            return;
         }
         registered = true;
         Hooks.packetReceived.add(function(packet:Object):Boolean
         {
            if(packet == null || packet.type != HISTORY)
            {
               return false;
            }
            try
            {
               var lines:Array = [];
               var n:uint = packet.readUint();
               for(var i:int = 0; i < int(Math.min(n,100)); i++)
               {
                  lines.push({"ago":packet.readUint(),"pid":packet.readUint(),"name":packet.readString(),
                     "text":packet.readString(),"officers":packet.ReceiveBool()});
               }
               showHistory(lines,0);
            }
            catch(e:Error)
            {
               PrivateServer.log("clans: chat history unreadable (" + e.message + ")");
            }
            return true;
         });
         Hooks.guildCreatePressed.add(function(screen:Object, button:uint):Boolean
         {
            if(PrivateServer.host == null)
            {
               return false;
            }
            try
            {
               create(screen);
            }
            catch(e:Error)
            {
               PrivateServer.log("clans: create failed (" + e.message + ")");
            }
            return true;
         });
         Hooks.guildCreateShown.add(function(screen:Object):void
         {
            if(PrivateServer.host == null)
            {
               return;
            }
            try
            {
               var gold:Object = screen.mGoldButton;
               gold.clip.visible = false;
               var idol:Object = screen.var_5734;
               idol.clip.x = gold.clip.x + (902.6 - 656.5) / 2;
               var glass:DisplayObjectContainer = GameUtil.GetMovieClip(idol.clip,"am_Glass") as DisplayObjectContainer;
               if(glass != null)
               {
                  var icon:DisplayObject = glass.getChildByName("am_Currency_Icon_Idol_49");
                  if(icon != null)
                  {
                     icon.visible = false;
                  }
                  var cost:TextField = glass.getChildByName("am_Cost") as TextField;
                  if(cost != null)
                  {
                     for each(var text:Object in screen.localizedTexts)
                     {
                        if(text.var_2586 == cost)
                        {
                           text.method_1245("UI_Guild_Creation");
                        }
                     }
                     var format:TextFormat = cost.getTextFormat();
                     format.align = TextFormatAlign.CENTER;
                     cost.setTextFormat(format);
                  }
               }
               idol.EnableButton();
               gold.EnableButton();
            }
            catch(e:Error)
            {
               PrivateServer.log("clans: create screen prices not hidden (" + e.message + ")");
            }
         });
      }

      private static function showHistory(lines:Array, tries:int) : void
      {
         var core:Object = Object(GameApp.mainInstance).game;
         var chat:Object = ScreenManager.screenChatBox;
         if(core == null || chat == null)
         {
            if(tries < 30)
            {
               setTimeout(function():void
               {
                  showHistory(lines,tries + 1);
               },500);
            }
            else
            {
               PrivateServer.log("clans: chat history not shown (no chat)");
            }
            return;
         }
         if(core.var_5791)
         {
            return;
         }
         var unread:Boolean = chat.mbReceivedChat;
         var flagged:Boolean = chat.mbIgnoreNotification;
         var now:Date = new Date();
         var shown:int = 0;
         try
         {
            chat.ReadUnsafeStatusText("Guild chat history: the last " + lines.length + (lines.length == 1 ? " message" : " messages"));
            for each(var line:Object in lines)
            {
               if(core.CheckIfIgnore(line.pid))
               {
                  continue;
               }
               var channel:uint = line.officers ? ChatChannelType.OFFICER_CHAT.mChatChannelTypeID : ChatChannelType.CLAN_CHAT.mChatChannelTypeID;
               chat.ReceiveChannelChat(channel,line.name,"[" + when(now,uint(line.ago)) + "] " + line.text,
                  line.pid == core.var_14924,line.pid);
               shown++;
            }
         }
         catch(e:Error)
         {
            PrivateServer.log("clans: chat history stopped (" + e.message + ")");
         }
         chat.mbReceivedChat = unread;
         chat.mbIgnoreNotification = flagged;
         PrivateServer.log("clans: chat history, " + shown + " of " + lines.length + " lines shown");
      }

      private static function when(now:Date, ago:uint) : String
      {
         var at:Date = new Date(now.time - ago * 1000);
         var hm:String = at.hours + ":" + (at.minutes < 10 ? "0" : "") + at.minutes;
         if(at.fullYear == now.fullYear && at.month == now.month && at.date == now.date)
         {
            return hm;
         }
         return ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][at.month] + " " + at.date + " " + hm;
      }

      private static function create(screen:Object) : void
      {
         var field:Object = screen.var_2981;
         var text:String = field.var_2586.text;
         if(text == null || text.length == 0 || text == field.var_14229)
         {
            text = "";
         }
         text = text.replace(/ +/g," ");
         if(text.indexOf(" ") == 0)
         {
            text = text.substr(1);
         }
         if(text.length > 0 && text.lastIndexOf(" ") == text.length - 1)
         {
            text = text.substr(0,text.length - 1);
         }
         if(text.length < 2 || text.length > 20)
         {
            screen.UpdateErrorText(28);
            return;
         }
         screen.var_7953.method_403(false);
         var core:Object = Object(GameApp.mainInstance).game;
         var packet:NetPacket = new NetPacket(CREATE);
         packet.method_7737(0);
         packet.writeString(text);
         core.sendToServer(packet);
         packet.DestroyPacket();
         PrivateServer.log("clans: asked to create \"" + text + "\"");
      }
   }
}
