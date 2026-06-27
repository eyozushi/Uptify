const { onSchedule } = require("firebase-functions/v2/scheduler");
const admin = require("firebase-admin");

admin.initializeApp();

// 朝の通知（毎朝7:00 JST）
exports.sendMorningNotification = onSchedule(
  { schedule: "0 22 * * *", timeZone: "UTC" },
  async () => {
    const message = {
      notification: {
        title: "Good Morning ☀️",
        body: "今日はどんな1日にしたい？",
      },
      data: {
        screen: "morning",
      },
      topic: "all_users",
    };

    try {
      await admin.messaging().send(message);
      console.log("✅ 朝の通知を送信しました");
    } catch (error) {
      console.error("❌ 朝の通知エラー:", error);
    }
  }
);

// 夜の通知（毎晩21:00 JST）
exports.sendEveningNotification = onSchedule(
  { schedule: "0 12 * * *", timeZone: "UTC" },
  async () => {
    const message = {
      notification: {
        title: "Good Evening 🌙",
        body: "今日1日どうだった？振り返ってみよう。",
      },
      data: {
        screen: "evening",
      },
      topic: "all_users",
    };

    try {
      await admin.messaging().send(message);
      console.log("✅ 夜の通知を送信しました");
    } catch (error) {
      console.error("❌ 夜の通知エラー:", error);
    }
  }
);