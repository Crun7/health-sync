import Foundation

struct ReadmeWriter {
    func readme(schemaVersion: Int, sources: [String], lastSync: Date) -> String {
        // Source names are user-controlled. Render them as indented code, never Markdown links.
        let labels = sources.sorted().map { name in
            "    " + name.components(separatedBy: .newlines).joined(separator: " ")
        }.joined(separator: "\n")
        return """
            # HealthExport

            Private Apple Health export · schema_version \(schemaVersion) · \(lastSync.ISO8601Format())

            Start with the daily summary. Open the matching raw file for individual readings.
            Both files should share date, timezone and generated_at. A mismatch can mean a sync is in progress.
            complete indicates that the local day has ended. Missing fields are unknown. Time zone changes can move day boundaries.

            先看每日摘要，逐条记录见原始文件。两份文件的日期、时区和生成时间应相同。
            complete 只表示当地当天已结束。缺失字段不能当作零。跨时区重新导出可能改变归属日期。

            ## daily/YYYY/YYYY-MM-DD.json

            - sleep · Main sleep and naps by source, assigned to wake day. 按来源分开统计主睡眠和小睡，单位为分钟。
            - heart · Heart rate in bpm and HRV SDNN in ms. 心率与心率变异性。
            - activity · HealthKit totals in steps, kcal, km and minutes. 活动汇总使用系统统计。
            - workouts · Sessions, heart rate, distance and energy. 体能训练记录。
            - recovery · Breathing, oxygen saturation and temperature. 呼吸频率、血氧百分比和摄氏温度等。
            - mind · Mindful minutes and mood entries. 正念分钟和心理状态。
            - body · Weight, body fat, lean mass and BMI. 体重、体脂率、去脂体重和身高体重指数。

            ## raw/YYYY-MM/YYYY-MM-DD.json

            samples contains individual measurements with units. See sleep_stages, workouts with optional hr_series,
            and state_of_mind for additional detail. Do not add overlapping sources together.
            逐次测量见 samples，另有睡眠分期、锻炼及可选心率序列、心情记录。不同设备的重复记录不要相加。

            ## Sources · 数据来源

            \(labels)
            """
    }
}
