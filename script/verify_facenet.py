import coremltools as ct
import numpy as np
import torch
from facenet_pytorch import MTCNN, InceptionResnetV1, fixed_image_standardization
from PIL import Image

# เปิดรูปเต็ม (ต้องเป็น JPEG/PNG)
full_image: Image.Image = Image.open("test-faces/face.jpg").convert("RGB")

# หาหน้าและครอบเป็น 160x160 โดยยังไม่ปรับค่าพิกเซล (0–255)
# ปิด post_process เพื่อให้ Core ML กับ PyTorch ได้พิกเซลชุดเดียวกัน แล้วต่างกันแค่ใครเป็นคนปรับค่า
face_detector: MTCNN = MTCNN(image_size=160, post_process=False)
raw_face_tensor: torch.Tensor | None = face_detector(full_image)
if raw_face_tensor is None:
    raise SystemExit("ไม่เจอใบหน้าในรูป")

# ฝั่ง Core ML: tensor (3, 160, 160) → ภาพ PIL (160, 160, 3) แล้วให้โมเดลปรับค่าเองผ่าน scale/bias
face_pixels: np.ndarray = raw_face_tensor.permute(1, 2, 0).byte().numpy()
face_image: Image.Image = Image.fromarray(face_pixels)
core_ml_model: ct.models.MLModel = ct.models.MLModel("models/FaceNet.mlpackage")
core_ml_embedding: np.ndarray = np.array(core_ml_model.predict({"faceImage": face_image})["embedding"]).flatten()

# ฝั่ง PyTorch: ปรับค่าเองด้วยสูตรเดียวกับตอนฝึก (พิกเซล − 127.5) ÷ 128
pytorch_model: InceptionResnetV1 = InceptionResnetV1(pretrained="vggface2").eval()
standardized_face: torch.Tensor = fixed_image_standardization(raw_face_tensor).unsqueeze(0)
with torch.no_grad():
    pytorch_embedding: np.ndarray = pytorch_model(standardized_face).numpy().flatten()

# ทั้งคู่ยาว 1 อยู่แล้ว ผลคูณจุด (dot product) จึงเท่ากับ cosine similarity
cosine_similarity: float = float(np.dot(core_ml_embedding, pytorch_embedding))
print("Core ML embedding length:", np.linalg.norm(core_ml_embedding))
print("cosine similarity (Core ML vs PyTorch):", cosine_similarity)
