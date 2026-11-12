import os

import coremltools as ct
import torch
from facenet_pytorch import InceptionResnetV1

# โหลดโมเดลที่ฝึกด้วย VGGFace2
face_embedding_model: InceptionResnetV1 = InceptionResnetV1(
    pretrained="vggface2"
).eval()

# ภาพสุ่ม 1 ภาพ: 3 ช่องสี ขนาด 160x160 (ขนาดที่โมเดลนี้ต้องการ)
random_face_image: torch.Tensor = torch.randn(1, 3, 160, 160)

with torch.no_grad():
    face_embedding: torch.Tensor = face_embedding_model(random_face_image)

print("embedding shape:", face_embedding.shape)
print("embedding length (L2 norm):", face_embedding.norm().item())

traced_face_embedding_model = torch.jit.trace(face_embedding_model, random_face_image)
converted_model = ct.convert(
    traced_face_embedding_model,
    inputs=[
        ct.ImageType(
            name="faceImage",
            shape=(1, 3, 160, 160),
            scale=1 / 128,
            bias=[-127.5 / 128, -127.5 / 128, -127.5 / 128],
        )
    ],
    outputs=[ct.TensorType(name="embedding")],
    minimum_deployment_target=ct.target.macOS26,
)

os.makedirs("models", exist_ok=True)
converted_model.save("models/FaceNet.mlpackage")
