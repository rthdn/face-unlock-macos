import itertools
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
from facenet_pytorch import MTCNN
from PIL import Image

face_detector: MTCNN = MTCNN(image_size=160, post_process=False)
core_ml_model: ct.models.MLModel = ct.models.MLModel("models/FaceNet.mlpackage")
image_paths: list[Path] = sorted(Path("test-faces").glob("*.jpg"))
face_embeddings: dict[str, np.ndarray] = {}

for image_path in image_paths:
    full_image: Image.Image = Image.open(image_path).convert("RGB")
    raw_face_tensor: torch.Tensor | None = face_detector(full_image)
    if raw_face_tensor is None:
        print("no face found:", image_path.name)
        continue
    face_pixels: np.ndarray = raw_face_tensor.permute(1, 2, 0).byte().numpy()
    face_image: Image.Image = Image.fromarray(face_pixels)
    core_ml_embedding: np.ndarray = np.array(
        core_ml_model.predict({"faceImage": face_image})["embedding"]
    ).flatten()
    face_embeddings[image_path.name] = core_ml_embedding

# ทั้งคู่ยาว 1 อยู่แล้ว ผลคูณจุดจึงเท่ากับ cosine similarity
for first_name, second_name in itertools.combinations(face_embeddings, 2):
    cosine_similarity: float = float(
        np.dot(face_embeddings[first_name], face_embeddings[second_name])
    )
    print(f"{first_name} vs {second_name}: {cosine_similarity:.3f}")
