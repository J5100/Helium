import Foundation
import SwiftUI

struct HFWeatherPlace: Identifiable {
    let label: String
    let code: String
    var id: String { label + "|" + code }
}

struct HFWeatherDirectory {
    var cities: [[String: Any]] = []
    var districts: [[String: Any]] = []

    static func load() -> HFWeatherDirectory {
        var result = HFWeatherDirectory()
        guard let path = Bundle.main.path(forResource: "hf_places", ofType: "plist"),
              let root = NSDictionary(contentsOfFile: path) as? [String: Any] else { return result }
        result.cities = root["cities"] as? [[String: Any]] ?? []
        result.districts = root["districts"] as? [[String: Any]] ?? []
        return result
    }
}

struct WeatherAddressStore {
    static let manualPath = "/var/mobile/Library/Preferences/com.leemin.helium.hfmanual.plist"

    static func currentLabel() -> String {
        guard let root = NSDictionary(contentsOfFile: manualPath) as? [String: Any] else { return "自动定位" }
        if (root["auto"] as? Bool) == true { return "自动定位" }
        return root["label"] as? String ?? "自动定位"
    }

    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in ["特别行政区", "自治区", "自治州", "自治县", "地区", "新区", "省", "市", "区", "县"] {
            if s.hasSuffix(suffix) && s.count > suffix.count {
                s.removeLast(suffix.count)
                break
            }
        }
        return s
    }

    static func saveStation(code: String, label: String) {
        let root: [String: Any] = ["names": [label], "label": label, "code": code]
        (root as NSDictionary).write(toFile: manualPath, atomically: true)
        let defaults = UserDefaults.standard
        defaults.set([label], forKey: "HFWeatherManualNames")
        defaults.set(label, forKey: "HFWeatherManualLabel")
        defaults.set(code, forKey: "HFWeatherManualCode")
        defaults.synchronize()
    }

    static func useAutoLocation() {
        let root: [String: Any] = ["auto": true]
        (root as NSDictionary).write(toFile: manualPath, atomically: true)
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "HFWeatherManualNames")
        defaults.removeObject(forKey: "HFWeatherManualLabel")
        defaults.removeObject(forKey: "HFWeatherManualCode")
        defaults.synchronize()
    }

    static func places(for query: String, in dir: HFWeatherDirectory) -> [HFWeatherPlace] {
        let q = normalize(query)
        if q.isEmpty { return [] }
        var rows: [[String: Any]] = []
        let provinceHit = dir.cities.contains { normalize($0["p"] as? String ?? "") == q }
        if provinceHit {
            rows = dir.cities.filter { normalize($0["p"] as? String ?? "") == q }
        } else if dir.districts.contains(where: { ($0["cn"] as? String ?? "") == q }) {
            rows = dir.districts.filter { ($0["cn"] as? String ?? "") == q }
        } else {
            rows = dir.districts.filter {
                let n = $0["n"] as? String ?? ""
                return n == q || (q.count >= 2 && (n.contains(q) || (n.count >= 2 && q.contains(n))))
            }
            if rows.isEmpty {
                rows = dir.cities.filter { ($0["n"] as? String ?? "").contains(q) || q.contains($0["n"] as? String ?? "") }
            }
        }
        return rows.compactMap {
            guard let label = $0["label"] as? String, let code = $0["code"] as? String else { return nil }
            return HFWeatherPlace(label: label, code: code)
        }
    }
}

struct WeatherAddressPickerView: View {
    @Environment(\.presentationMode) var presentationMode
    @State private var query: String = ""
    private let directory = HFWeatherDirectory.load()

    private var results: [HFWeatherPlace] {
        WeatherAddressStore.places(for: query, in: directory)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField("输入省、市或区县，如广东、深圳、龙岗区", text: $query)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                List {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Section {
                            Button(action: {
                                WeatherAddressStore.useAutoLocation()
                                presentationMode.wrappedValue.dismiss()
                            }) {
                                HStack {
                                    Image(systemName: "location.fill")
                                    Text("使用自动定位")
                                }
                            }
                        } footer: {
                            Text("搜索是完全离线的；选择区县后保存对应的中央气象台站点，不依赖系统定位。")
                        }
                    } else if results.isEmpty {
                        Text("未找到地址，请换一个更完整的城市或区县名")
                            .foregroundColor(.secondary)
                    } else {
                        Section {
                            ForEach(results) { place in
                                Button(action: {
                                    WeatherAddressStore.saveStation(code: place.code, label: place.label)
                                    presentationMode.wrappedValue.dismiss()
                                }) {
                                    HStack {
                                        Text(place.label).foregroundColor(.primary)
                                        Spacer()
                                        if WeatherAddressStore.currentLabel() == place.label {
                                            Image(systemName: "checkmark").foregroundColor(.blue)
                                        }
                                    }
                                }
                            }
                        } footer: {
                            Text("点选地址即保存对应站点；同一城市的多个区可能共用市级气象站。")
                        }
                    }
                }
            }
            .navigationTitle("选择天气地址")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(leading: Button("取消") { presentationMode.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
