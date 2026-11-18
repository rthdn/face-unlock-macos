"""วัดว่า "คนอื่น" ได้คะแนนความคล้ายกับหน้าเจ้าของสูงแค่ไหน เพื่อตรวจว่าเกณฑ์ 0.7 ปลอดภัยไหม

ใช้ชุดข้อมูล LFW (Labeled Faces in the Wild) ที่ดาวน์โหลดผ่าน scikit-learn ไว้นอก repo:
    python -c "from sklearn.datasets import fetch_lfw_people; fetch_lfw_people(min_faces_per_person=70)"

เทียบกับ 2 แหล่งของหน้าเจ้าของ:
    1. รูป test-faces/me_*.jpg (ครอบด้วย MTCNN แบบเดียวกับ LFW)
    2. face-profile.json ที่ enroll จากกล้อง Mac ในแอป (ตรงกับการใช้งานจริงมากกว่า)

พิมพ์แค่ตัวเลขสรุปและชื่อบุคคลสาธารณะที่คล้ายที่สุด ไม่พิมพ์ embedding ใดๆ
"""

import json
import random
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
from facenet_pytorch import MTCNN
from PIL import Image

LFW_FOLDER: Path = Path.home() / "scikit_learn_data" / "lfw_home" / "lfw_funneled"
OWNER_PHOTOS_FOLDER: Path = Path("test-faces")
ENROLLED_PROFILE_PATH: Path = (
    Path.home() / "Library" / "Application Support" / "FaceUnlock" / "face-profile.json"
)
MODEL_PATH: str = "models/FaceNet.mlpackage"

# สุ่ม 1 รูปต่อคน จากคนทั้งหมด ~5,700 คน (seed คงที่ ให้รันซ้ำได้ผลเดิม)
SAMPLED_PERSON_COUNT: int = 1000
RANDOM_SEED: int = 0

REPORTED_THRESHOLDS: list[float] = [0.4, 0.5, 0.6, 0.7]

face_detector: MTCNN = MTCNN(image_size=160, post_process=False)
core_ml_model: ct.models.MLModel = ct.models.MLModel(MODEL_PATH)


def face_embedding(image_path: Path) -> np.ndarray | None:
    """ครอบหน้าด้วย MTCNN แล้วคำนวณ embedding ด้วย Core ML (ไม่เจอหน้า → None)"""
    full_image: Image.Image = Image.open(image_path).convert("RGB")
    raw_face_tensor: torch.Tensor | None = face_detector(full_image)
    if raw_face_tensor is None:
        return None
    face_pixels: np.ndarray = raw_face_tensor.permute(1, 2, 0).byte().numpy()
    face_image: Image.Image = Image.fromarray(face_pixels)
    prediction: dict = core_ml_model.predict({"faceImage": face_image})
    return np.array(prediction["embedding"], dtype=np.float32).flatten()


def highest_similarity(owner_embeddings: np.ndarray, other_embedding: np.ndarray) -> float:
    """ค่าสูงสุดของ dot product (ทุกตัวยาว 1 → เท่ากับ cosine similarity) เหมือน FaceProfile.highestSimilarity"""
    return float(np.max(owner_embeddings @ other_embedding))


def load_owner_photo_embeddings() -> np.ndarray:
    owner_embeddings: list[np.ndarray] = []
    for photo_path in sorted(OWNER_PHOTOS_FOLDER.glob("me_*.jpg")):
        embedding: np.ndarray | None = face_embedding(photo_path)
        if embedding is not None:
            owner_embeddings.append(embedding)
    return np.stack(owner_embeddings)


def load_enrolled_profile_embeddings() -> np.ndarray | None:
    # ข้อมูลชีวภาพ: อ่านในเครื่องเพื่อคำนวณเท่านั้น ห้าม print หรือบันทึกที่อื่น
    if not ENROLLED_PROFILE_PATH.exists():
        return None
    enrolled_profile: dict = json.loads(ENROLLED_PROFILE_PATH.read_text())
    return np.array(enrolled_profile["embeddings"], dtype=np.float32)


def sample_one_photo_per_person() -> list[Path]:
    person_folders: list[Path] = sorted(folder for folder in LFW_FOLDER.iterdir() if folder.is_dir())
    sampled_folders: list[Path] = random.Random(RANDOM_SEED).sample(
        person_folders, min(SAMPLED_PERSON_COUNT, len(person_folders))
    )
    return [sorted(folder.glob("*.jpg"))[0] for folder in sampled_folders]


def print_report(title: str, scores_by_person: dict[str, float]) -> None:
    scores: np.ndarray = np.array(list(scores_by_person.values()))
    print(f"\n=== {title} ({len(scores)} people) ===")
    print(f"highest: {scores.max():.3f}")
    print(f"99th percentile: {np.percentile(scores, 99):.3f}")
    print(f"mean: {scores.mean():.3f}")
    for threshold in REPORTED_THRESHOLDS:
        count_at_or_above: int = int((scores >= threshold).sum())
        print(f"people >= {threshold}: {count_at_or_above}")
    most_similar: list[tuple[str, float]] = sorted(
        scores_by_person.items(), key=lambda name_and_score: name_and_score[1], reverse=True
    )[:5]
    print("most similar:", ", ".join(f"{name} {score:.3f}" for name, score in most_similar))


def main() -> None:
    owner_photo_embeddings: np.ndarray = load_owner_photo_embeddings()
    enrolled_profile_embeddings: np.ndarray | None = load_enrolled_profile_embeddings()
    print("owner photos:", len(owner_photo_embeddings))
    print("enrolled profile embeddings:", 0 if enrolled_profile_embeddings is None else len(enrolled_profile_embeddings))

    scores_against_photos: dict[str, float] = {}
    scores_against_profile: dict[str, float] = {}
    skipped_photo_count: int = 0

    for photo_path in sample_one_photo_per_person():
        other_embedding: np.ndarray | None = face_embedding(photo_path)
        if other_embedding is None:
            skipped_photo_count += 1
            continue
        person_name: str = photo_path.parent.name
        scores_against_photos[person_name] = highest_similarity(owner_photo_embeddings, other_embedding)
        if enrolled_profile_embeddings is not None:
            scores_against_profile[person_name] = highest_similarity(
                enrolled_profile_embeddings, other_embedding
            )

    print("skipped (no face found):", skipped_photo_count)
    print_report("vs owner photos (MTCNN crop)", scores_against_photos)
    if scores_against_profile:
        print_report("vs enrolled profile (Mac camera, Vision crop)", scores_against_profile)


if __name__ == "__main__":
    main()
