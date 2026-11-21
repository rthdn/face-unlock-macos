"""แปลงโมเดล anti-spoofing ของ Minivision (Silent-Face-Anti-Spoofing, Apache-2.0) เป็น Core ML

ใช้ 2 โมเดลคู่กัน แต่ละตัว crop ภาพรอบหน้าคนละขนาด:
    2.7_80x80_MiniFASNetV2.pth      → models/AntiSpoofScale27.mlpackage  (กรอบหน้า × 2.7)
    4_0_0_80x80_MiniFASNetV1SE.pth  → models/AntiSpoofScale40.mlpackage  (กรอบหน้า × 4.0)

ไม่ได้เก็บโค้ดหรือ weight ของ Minivision ไว้ใน repo: clone repo ของเขาเองแล้วส่ง path เข้ามา
    git clone --depth 1 https://github.com/minivision-ai/Silent-Face-Anti-Spoofing.git <folder>
    python script/convert_antispoof.py <folder> [ภาพทดสอบ.jpg ...]

การเตรียมภาพของต้นฉบับ (ผิดแล้วไม่มี error แต่ผลจะมั่ว):
- ลำดับสี BGR และค่าพิกเซลดิบ 0–255 (ต้นฉบับไม่หาร 255: บรรทัด .div(255) ใน to_tensor ถูก comment ไว้)
- crop = กรอบหน้า × scale ไม่เกินขนาดภาพ ถ้าล้นขอบให้เลื่อนกรอบเข้ามา (ไม่เติมขอบ) แล้วย่อเป็น 80×80 (ไม่รักษาสัดส่วน)
- output = softmax 3 คลาส, คลาส 1 = หน้าจริง; ต้นฉบับรวม 2 โมเดลด้วยการบวก softmax แล้วหาร 2
"""

import sys
from collections import OrderedDict
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
import torch.nn.functional as F
from PIL import Image, ImageOps

INPUT_SIZE: int = 80
OUTPUT_FOLDER: Path = Path("models")


class SoftmaxOutput(torch.nn.Module):
    """ใส่ softmax ไว้ในโมเดลเลย แอปจะได้ความน่าจะเป็นตรงๆ ไม่ต้องคำนวณเอง"""

    def __init__(self, network: torch.nn.Module) -> None:
        super().__init__()
        self.network: torch.nn.Module = network

    def forward(self, image: torch.Tensor) -> torch.Tensor:
        return F.softmax(self.network(image), dim=1)


def load_network(repo_folder: Path, file_name: str) -> torch.nn.Module:
    # import โค้ดโครงสร้างโมเดลจาก repo ที่ clone มา (ไฟล์นี้เป็น PyTorch ล้วน ไม่มีการอ่านไฟล์/เรียกเน็ต)
    sys.path.insert(0, str(repo_folder))
    from src.model_lib.MiniFASNet import MiniFASNetV1SE, MiniFASNetV2

    model_factories = {"MiniFASNetV2": MiniFASNetV2, "MiniFASNetV1SE": MiniFASNetV1SE}
    model_type: str = file_name.removesuffix(".pth").split("_")[-1]
    kernel_size: tuple[int, int] = ((INPUT_SIZE + 15) // 16, (INPUT_SIZE + 15) // 16)
    network: torch.nn.Module = model_factories[model_type](conv6_kernel=kernel_size)

    # weights_only=True: ไฟล์ .pth จากอินเทอร์เน็ตเป็น pickle ห้ามให้รันโค้ดตอนโหลด
    weights_path: Path = repo_folder / "resources" / "anti_spoof_models" / file_name
    state_dict = torch.load(weights_path, map_location="cpu", weights_only=True)
    clean_state_dict = OrderedDict((key.removeprefix("module."), value) for key, value in state_dict.items())
    network.load_state_dict(clean_state_dict)
    return network.eval()


def convert(network: torch.nn.Module, output_name: str, description: str) -> ct.models.MLModel:
    wrapped: SoftmaxOutput = SoftmaxOutput(network).eval()
    example_input: torch.Tensor = torch.rand(1, 3, INPUT_SIZE, INPUT_SIZE) * 255
    traced = torch.jit.trace(wrapped, example_input)
    mlmodel = ct.convert(
        traced,
        inputs=[
            ct.ImageType(
                name="image",
                shape=(1, 3, INPUT_SIZE, INPUT_SIZE),
                # ค่าดิบ 0–255 ไม่ normalize และใช้ลำดับสี BGR ตามต้นฉบับ
                scale=1.0,
                color_layout=ct.colorlayout.BGR,
            )
        ],
        outputs=[ct.TensorType(name="probabilities")],
        minimum_deployment_target=ct.target.macOS26,
    )
    mlmodel.short_description = description
    output_path: Path = OUTPUT_FOLDER / output_name
    mlmodel.save(str(output_path))
    print(f"saved {output_path}")
    return mlmodel


def crop_patch(bgr_pixels: np.ndarray, face_box: list[float], crop_scale: float) -> np.ndarray:
    """crop แบบเดียวกับ CropImage ของต้นฉบับ: ขยายกรอบ, ไม่เกินภาพ, เลื่อนเข้ามาถ้าล้นขอบ"""
    image_height, image_width = bgr_pixels.shape[:2]
    box_x, box_y, box_width, box_height = face_box
    scale: float = min((image_height - 1) / box_height, (image_width - 1) / box_width, crop_scale)
    new_width: float = box_width * scale
    new_height: float = box_height * scale
    center_x: float = box_x + box_width / 2
    center_y: float = box_y + box_height / 2
    left, top = center_x - new_width / 2, center_y - new_height / 2
    right, bottom = center_x + new_width / 2, center_y + new_height / 2
    if left < 0:
        right -= left
        left = 0
    if top < 0:
        bottom -= top
        top = 0
    if right > image_width - 1:
        left -= right - image_width + 1
        right = image_width - 1
    if bottom > image_height - 1:
        top -= bottom - image_height + 1
        bottom = image_height - 1
    patch: np.ndarray = bgr_pixels[int(top):int(bottom) + 1, int(left):int(right) + 1]
    return np.asarray(Image.fromarray(patch[:, :, ::-1]).resize((INPUT_SIZE, INPUT_SIZE), Image.BILINEAR))[:, :, ::-1]


def verify(converted: list[tuple[torch.nn.Module, ct.models.MLModel, float]], image_paths: list[Path]) -> None:
    """เทียบ Core ML กับ PyTorch บนภาพจริง (หาหน้าด้วย MTCNN เฉพาะตอนตรวจ; ในแอปใช้กรอบจาก Vision)"""
    from facenet_pytorch import MTCNN

    face_detector: MTCNN = MTCNN(keep_all=False, device="cpu")
    for image_path in image_paths:
        rgb_image: Image.Image = ImageOps.exif_transpose(Image.open(image_path)).convert("RGB")
        boxes, _ = face_detector.detect(rgb_image)
        if boxes is None:
            print(f"{image_path.name}: no face found")
            continue
        left, top, right, bottom = boxes[0]
        face_box: list[float] = [left, top, right - left, bottom - top]
        bgr_pixels: np.ndarray = np.ascontiguousarray(np.asarray(rgb_image)[:, :, ::-1])
        torch_real: float = 0.0
        coreml_real: float = 0.0
        for network, mlmodel, crop_scale in converted:
            patch: np.ndarray = crop_patch(bgr_pixels, face_box, crop_scale)
            patch_tensor: torch.Tensor = torch.from_numpy(patch.transpose(2, 0, 1).copy()).float().unsqueeze(0)
            with torch.no_grad():
                torch_real += F.softmax(network(patch_tensor), dim=1)[0, 1].item() / 2
            # Core ML รับภาพ PIL แบบ RGB แล้วสลับเป็น BGR เองตาม color_layout
            patch_image: Image.Image = Image.fromarray(np.ascontiguousarray(patch[:, :, ::-1]))
            coreml_real += float(np.array(mlmodel.predict({"image": patch_image})["probabilities"]).reshape(-1)[1]) / 2
        print(f"{image_path.name}: real probability torch={torch_real:.4f} coreml={coreml_real:.4f}")


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit("usage: python script/convert_antispoof.py <Silent-Face-Anti-Spoofing folder> [test image ...]")
    repo_folder: Path = Path(sys.argv[1])
    image_paths: list[Path] = [Path(argument) for argument in sys.argv[2:]]
    OUTPUT_FOLDER.mkdir(exist_ok=True)

    converted: list[tuple[torch.nn.Module, ct.models.MLModel, float]] = []
    for file_name, output_name, crop_scale in [
        ("2.7_80x80_MiniFASNetV2.pth", "AntiSpoofScale27.mlpackage", 2.7),
        ("4_0_0_80x80_MiniFASNetV1SE.pth", "AntiSpoofScale40.mlpackage", 4.0),
    ]:
        network: torch.nn.Module = load_network(repo_folder, file_name)
        description: str = (
            f"Minivision Silent-Face-Anti-Spoofing {file_name} (Apache-2.0). "
            f"Input: BGR 0-255, face box x{crop_scale} crop resized to 80x80. Output: softmax, index 1 = real face"
        )
        mlmodel: ct.models.MLModel = convert(network, output_name, description)
        converted.append((network, mlmodel, crop_scale))

    if image_paths:
        verify(converted, image_paths)


if __name__ == "__main__":
    main()
