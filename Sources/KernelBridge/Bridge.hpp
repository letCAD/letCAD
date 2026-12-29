// Shared by the bridge's files: what a `KBShape` is, and how to catch what Open Cascade throws.
#pragma once

#include "KernelBridge.h"

#include <cmath>
#include <cstdlib>
#include <mutex>
#include <new>

#include <NCollection_IndexedMap.hxx>
#include <TopAbs_ShapeEnum.hxx>
#include <TopExp.hxx>
#include <TopTools_ShapeMapHasher.hxx>
#include <TopoDS.hxx>
#include <TopoDS_Edge.hxx>
#include <TopoDS_Face.hxx>
#include <TopoDS_Shape.hxx>
#include <TopoDS_Vertex.hxx>
#include <TopoDS_Wire.hxx>
#include <gp_Dir.hxx>
#include <gp_Pnt.hxx>
#include <gp_Vec.hxx>

struct KBShape {
    TopoDS_Shape shape;
};

using ShapeMap = NCollection_IndexedMap<TopoDS_Shape, TopTools_ShapeMapHasher>;

inline gp_Pnt point(KBVector v) { return gp_Pnt(v.x, v.y, v.z); }
inline gp_Vec vector(KBVector v) { return gp_Vec(v.x, v.y, v.z); }
inline gp_Dir direction(KBVector v) { return gp_Dir(v.x, v.y, v.z); }  // throws for no length
inline KBVector out(const gp_XYZ &p) { return {p.X(), p.Y(), p.Z()}; }

inline bool isFinite(double d) { return std::isfinite(d); }
inline bool isFinite(KBVector v) { return isFinite(v.x) && isFinite(v.y) && isFinite(v.z); }

inline ShapeMap parts(const TopoDS_Shape &shape, TopAbs_ShapeEnum kind) {
    ShapeMap map;
    if (!shape.IsNull()) TopExp::MapShapes(shape, kind, map);
    return map;
}

// nothing, when a number names none of them
inline TopoDS_Shape part(const ShapeMap &map, int32_t index) {
    return index >= 0 && index < map.Extent() ? map(index + 1) : TopoDS_Shape();
}

// what the body makes, or NULL when it makes nothing or throws
template <typename Body> KBMade made(Body body) noexcept {
    try {
        const TopoDS_Shape shape = body();
        return shape.IsNull() ? nullptr : new KBShape{shape};
    } catch (...) {
        return nullptr;
    }
}

template <typename Value, typename Body> Value answer(Value otherwise, Body body) noexcept {
    try {
        return body();
    } catch (...) {
        return otherwise;
    }
}

template <typename Value> Value *allocate(size_t count) {
    auto *memory = static_cast<Value *>(std::calloc(count > 0 ? count : 1, sizeof(Value)));
    if (!memory) throw std::bad_alloc();
    return memory;
}

// Open Cascade's file readers and writers share settings between threads
std::mutex &filesLock();
