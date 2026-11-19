import SwiftUI

/// หน้าในหน้าต่าง Settings (รายการใน sidebar)
///
/// `CaseIterable`: ได้ `allCases` ไว้วนสร้างรายการ sidebar
/// `Identifiable`: `List` / `ForEach` ต้องรู้ว่าแต่ละแถวคือตัวไหน
enum SettingsPane: String, CaseIterable, Identifiable {
    case face
    case password
    case general

    var id: String {
        return rawValue
    }

    var title: String {
        switch self {
        case .face: return "Face"
        case .password: return "Password"
        case .general: return "General"
        }
    }

    var symbolName: String {
        switch self {
        case .face: return "person.fill.viewfinder"
        case .password: return "key"
        case .general: return "gearshape"
        }
    }
}

struct SettingsView: View {
    // pane ที่เลือกอยู่: เก็บใน view เอง (@State) เพราะ AppDelegate ไม่ต้องรู้
    @State private var selectedPane: SettingsPane? = .face

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $selectedPane) { settingsPane in
                Label(settingsPane.title, systemImage: settingsPane.symbolName)
                    .tag(settingsPane)
            }
            // ล็อกความกว้าง sidebar ไม่ให้ลากยืดหด
            .navigationSplitViewColumnWidth(min: 180, ideal: 180, max: 180)
            // หน้า Settings ไม่ต้องมีปุ่มซ่อน sidebar
            .toolbar(removing: .sidebarToggle)
        } detail: {
            // Group: ห่อ switch ให้เป็น view ก้อนเดียว จะได้ใส่ modifier (.navigationTitle) ได้
            Group {
                switch selectedPane {
                case .face:
                    Text("Face")
                case .password:
                    Text("Password")
                case .general:
                    Text("General")
                case nil:
                    Text("Select a section")
                }
            }
            // ชื่อบนแถบหัวหน้าต่างเปลี่ยนตามหน้าที่เลือก (?? = ถ้าเป็น nil ใช้ "Settings")
            .navigationTitle(selectedPane?.title ?? "Settings")
            // แต่ละหน้าต้องเป็นเนื้อหาที่เลื่อนได้ (Form / ScrollView)
            // ถ้าเป็น view ธรรมดา toolbar จะวาดเส้นแข็งใต้ชื่อหน้า แทน scroll edge effect ของ macOS 26
        }
        .frame(width: 600, height: 560)
    }
}
