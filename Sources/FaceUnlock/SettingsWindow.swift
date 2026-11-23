import AVFoundation
import OSLog
import SwiftUI

struct GeneralSettingsView: View {
    // ค่าที่ Toggle ผูกอยู่ ตั้งต้นจากระบบ
    @State private var isStartAtLoginEnabled: Bool = LoginItem.isEnabled

    var body: some View {
        Form {
            Section {
                Toggle("Start at Login", isOn: $isStartAtLoginEnabled)
            } footer: {
                Text("Face Unlock runs in the background to scan your face when your Mac wakes.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: isStartAtLoginEnabled) { _, shouldEnable in
            // กันวนซ้ำ: ถ้าระบบตรงกับที่ขออยู่แล้ว (เช่นเพิ่งอ่านค่ากลับมา) ไม่ต้องทำอะไร
            guard shouldEnable != LoginItem.isEnabled else { return }
            do {
                try LoginItem.setEnabled(shouldEnable)
            } catch {
                Logger.app.error("start at login failed: \(error.localizedDescription, privacy: .public)")
            }
            if LoginItem.requiresApproval {
                Logger.app.notice("approve FaceUnlock in System Settings → General → Login Items")
            }
            // แสดงค่าจริงจากระบบเสมอ: ถ้าลงทะเบียนไม่สำเร็จ สวิตช์จะเด้งกลับ
            isStartAtLoginEnabled = LoginItem.isEnabled
        }
        .onAppear {
            // อาจถูกเปลี่ยนจาก System Settings ระหว่างที่หน้าต่างปิดอยู่
            isStartAtLoginEnabled = LoginItem.isEnabled
        }
    }
}

struct PasswordSettingsView: View {
    // ข้อความในช่อง: ล้างทิ้งทันทีหลังกด Save และเมื่อออกจากหน้านี้
    @State private var passwordText: String = ""

    // มีรหัสเก็บใน Keychain แล้วหรือยัง (เช็กโดยไม่อ่านรหัสออกมา)
    @State private var isPasswordSet: Bool = PasswordStore.isPasswordSet

    // ครั้งล่าสุดที่กด Save รหัสไม่ตรงกับรหัส login → ไม่บันทึก และแสดงข้อความแดง
    @State private var isLastAttemptIncorrect: Bool = false

    // รหัสที่เก็บไว้ไม่ตรงกับรหัส login แล้ว (ตรวจเจอตอนจะพิมพ์บนหน้าจอล็อก)
    @State private var isSavedPasswordOutdated: Bool = PasswordStore.isSavedPasswordOutdated

    var body: some View {
        Form {
            Section {
                SecureField(
                    text: $passwordText,
                    prompt: Text(isPasswordSet ? "••••••••" : "Enter your login password")
                ) {
                    Text("Mac Login Password")
                }
                .onSubmit {
                    savePassword()
                }
                if isLastAttemptIncorrect {
                    Label("Incorrect password. It was not saved.", systemImage: "xmark.circle.fill")
                        .foregroundStyle(.red)
                }
            } footer: {
                Text(
                    "Stored in your Keychain and typed on the lock screen after your face is recognized. "
                        + "It is checked against your login password before it is saved."
                )
            }

            Section {
                HStack {
                    if isPasswordSet && isSavedPasswordOutdated {
                        Label(
                            "Saved password no longer matches your login password",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(.orange)
                    } else if isPasswordSet {
                        Label("Password saved", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("No password set", systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Button("Save") {
                        savePassword()
                    }
                    .disabled(passwordText.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            isPasswordSet = PasswordStore.isPasswordSet
            isSavedPasswordOutdated = PasswordStore.isSavedPasswordOutdated
        }
        .onDisappear {
            // พิมพ์ค้างไว้แล้วเปลี่ยนหน้า / ปิดหน้าต่าง: ไม่ให้รหัสค้างใน @State
            passwordText = ""
            isLastAttemptIncorrect = false
        }
    }

    func savePassword() {
        // onSubmit (กด Return) เรียกได้แม้ช่องว่าง: กันไว้ที่นี่ด้วย
        guard !passwordText.isEmpty else { return }
        // ตรวจกับรหัส login ก่อน: รหัสผิดไม่บันทึก (ไม่งั้นจะถูกพิมพ์เป็น login ผิดทุกครั้งที่สแกนผ่าน)
        // ตรวจไม่ได้ (.couldNotCheck) → บันทึกตามเดิม
        if PasswordVerifier.check(passwordText) == .incorrect {
            isLastAttemptIncorrect = true
            Logger.app.error("password not saved: does not match the login password")
        } else {
            isLastAttemptIncorrect = false
            do {
                try PasswordStore.save(password: passwordText)
                // รหัสใหม่ถูกต้องแล้ว: กลับมาพิมพ์บนหน้าจอล็อกได้
                PasswordStore.isSavedPasswordOutdated = false
                Logger.app.notice("password saved")
            } catch {
                Logger.app.error("password save failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        // ล้างช่องเสมอ ทั้งสำเร็จและล้มเหลว
        passwordText = ""
        // อ่านค่าจริงจาก Keychain กลับมา ไม่ตั้ง true เอง
        isPasswordSet = PasswordStore.isPasswordSet
        isSavedPasswordOutdated = PasswordStore.isSavedPasswordOutdated
    }
}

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
}

/// หน้าที่แอปเรียนรู้เพิ่มเองหลังปลดล็อกด้วยรหัส: บอกจำนวน และลบทิ้งได้ (ชุดที่ enroll ไว้ไม่ถูกแตะ)
struct LearnedAppearancesSection: View {
    @State private var learnedCount: Int = FaceProfileStore.learnedEmbeddingCount()

    var body: some View {
        Section {
            HStack {
                Text(learnedCount == 0 ? "No learned appearances" : "\(learnedCount) learned appearances")
                Spacer()
                Button("Reset") {
                    do {
                        try FaceProfileStore.clearLearnedEmbeddings()
                    } catch {
                        Logger.app.error(
                            "reset learned appearances failed: \(error.localizedDescription, privacy: .public)")
                    }
                    learnedCount = FaceProfileStore.learnedEmbeddingCount()
                }
                .disabled(learnedCount == 0)
            }
        } footer: {
            Text(
                "If your face is almost recognized and you then unlock with your password, Face Unlock remembers how you looked "
                    + "(light, glasses) so it works next time. Enrolling again also resets this."
            )
        }
        .onAppear {
            learnedCount = FaceProfileStore.learnedEmbeddingCount()
        }
    }
}

struct SettingsView: View {
    // ของจาก AppDelegate สำหรับหน้า Face (EnrollmentView)
    let enrollmentProgress: EnrollmentProgress
    let captureSession: AVCaptureSession
    let onStartEnrollment: () -> Void
    let onFinishEnrollment: () -> Void

    // pane ที่เลือกอยู่: เก็บใน view เอง (@State) เพราะ AppDelegate ไม่ต้องรู้
    @State private var selectedPane: SettingsPane? = .face

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $selectedPane) { settingsPane in
                Text(settingsPane.title)
                    .tag(settingsPane)
                    // ไม่มีไอคอนข้างหน้า: ขยับข้อความเข้ามาไม่ให้ชิดขอบแถบที่เลือก
                    .padding(.leading, 4)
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
                    // Form + Section: ได้การ์ดพื้นหลังแบบเดียวกับหน้า General / Password
                    // Form เลื่อนได้ในตัว จึงไม่มีเส้นใต้ชื่อหน้า
                    Form {
                        Section {
                            EnrollmentView(
                                progress: enrollmentProgress,
                                captureSession: captureSession,
                                onStart: onStartEnrollment,
                                onClose: onFinishEnrollment
                            )
                            // แถวใน Form ชิดซ้ายเป็นค่าเริ่มต้น: ขยายเต็มความกว้างให้เนื้อหาอยู่กลางการ์ด
                            .frame(maxWidth: .infinity)
                        }

                        LearnedAppearancesSection()
                    }
                    .formStyle(.grouped)
                    // เปลี่ยนไปหน้าอื่นระหว่างสแกน → หยุดกล้อง ไม่ save
                    .onDisappear {
                        onFinishEnrollment()
                    }
                case .password:
                    PasswordSettingsView()
                case .general:
                    GeneralSettingsView()
                case nil:
                    Text("Select a section")
                }
            }
            // ชื่อบนแถบหัวหน้าต่างเปลี่ยนตามหน้าที่เลือก (?? = ถ้าเป็น nil ใช้ "Settings")
            .navigationTitle(selectedPane?.title ?? "Settings")
            // ช่องว่างใน toolbar (ไม่มีปุ่ม): ทำให้หน้าต่างมี toolbar จริง แถวบนสูงขึ้น 32 → 52 pt แบบ System Settings
            .toolbar {
                ToolbarSpacer(.flexible)
            }
            // แต่ละหน้าต้องเป็นเนื้อหาที่เลื่อนได้ (Form / ScrollView)
            // ถ้าเป็น view ธรรมดา toolbar จะวาดเส้นแข็งใต้ชื่อหน้า แทน scroll edge effect ของ macOS 26
        }
        .frame(width: 600, height: 560)
    }
}
